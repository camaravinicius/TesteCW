import streamlit as st
import mysql.connector
import pandas as pd
import time
import sys
from streamlit.web import cli as stcli
from datetime import datetime, timedelta
import numpy as np
import plotly.express as px 

# --- 1. CLASSE DE INTELIGÊNCIA ---
#Detects anomalies using a Rolling Window Z-Score model.
#Estratégia de Monitoramento (Model): 
#Z-Score, que permite ao sistema aprender o que é "normal" para cada horário do dia
#Para determinar se o comportamento está "acima do normal", 
#foi adotado um modelo estatístico de Média Móvel com Z-Score.
#Por que? O tráfego de transações varia ao longo do dia. Um número fixo (ex: "alertar se > 50 erros") 
#pode gerar falsos positivos no horário de pico e falsos negativos na madrugada.
#Como funciona: Calculamos a média e o desvio padrão dos últimos 60 minutos. Se o valor atual exceder 
#o desvio padrão, disparameos um alerta. Adicionei também um limiar mínimo (ex: mínimo 5 erros) 
#para evitar alertas irrelevantes quando o volume é muito baixo.


class AnomalyDetector:
    #O Conceito de Janela Móvel (window_size=60)
    def __init__(self, window_size=60, threshold_std=3, min_count_filter=5):
        '''
        Os Filtros de Segurança
        Para evitar alertas falsos, o script aplica duas travas:
        threshold_std=3: Na estatística, um valor com Z-Score maior que 3 é considerado um "Outlier" 
        (algo muito raro, que ocorre em menos de 0,3% das vezes). É o que define que a anomalia é real.
        min_count_filter=5: Esta é a trava de "ruído". Imagine que a média de erros é 0,1 e ocorrem 2 erros. 
        O Z-Score seria altíssimo, mas 2 erros ainda é um número muito baixo para incomodar a equipe. 
        Esse filtro garante que só alertamos se o volume for relevante
         '''
        self.window_size = window_size
        self.threshold_std = threshold_std
        self.min_count_filter = min_count_filter
        self.history = []

    def update(self, value): # Toda vez que um novo minuto chega, ele entra na lista history 
        self.history.append(value)
        if len(self.history) > self.window_size:
            self.history.pop(0)# Se a lista passar de 60, ele remove o valor mais antigo(pop(0))
            # Isso permite que o sistema se adapte. Se o tráfego sobe ao meio-dia, a "média normal" sobe junto. 
            # Se cai na madrugada, a média desce

    def is_anomaly(self, value):
        if len(self.history) < 10: return False, 0.0 
        mean = np.mean(self.history)# A soma dos últimos 60 minutos dividida por 60. Representa o comportamento esperado
        std = np.std(self.history) # STD = Desvio Padrão. Mede a "volatilidade". Se os erros variam muito (ex: 2, 10, 5, 15), o desvio é alto. Se são estáveis (ex: 4, 5, 4, 6), o desvio é baixo
        if std == 0: return (value > mean + self.min_count_filter), 0.0 # mean é a média
        z_score = (value - mean) / std # <- Fórmula do Z-Score
        is_abnormal = (z_score > self.threshold_std) and (value > self.min_count_filter) # is_abormal - É uma anomalia se: O valor estiver muito longe da média recente (Z > 3) E o número absoluto for significativo (Valor > 5)
        return is_abnormal, z_score

# --- 2. FUNÇÕES DE BANCO DE DADOS ---
def get_db_connection():
    return mysql.connector.connect(
        host='127.0.0.1', 
        user='root', 
        password='senha123', 
        database='teste_cw',
        autocommit=True
    )

def salvar_alerta_no_banco(metric, value, timestamp, score):
    try:
        conn = get_db_connection()
        cursor = conn.cursor()
        query = """INSERT INTO incident_logs (timestamp, metric, value, reason, recommendation) 
                   VALUES (%s, %s, %s, %s, %s)"""
        reason = f"Anomalia (Z-Score: {score:.2f})"
        cursor.execute(query, (timestamp, metric, value, reason, "Check System Health"))
        conn.commit()
        cursor.close()
        conn.close()
        return True
    except:
        return False

def fetch_recent_incidents():
    try:
        conn = get_db_connection()
        df = pd.read_sql("SELECT timestamp, metric, value, reason FROM incident_logs ORDER BY timestamp DESC", conn)
        conn.close()
        return df
    except:
        return pd.DataFrame()

# --- 3. CONFIGURAÇÃO DE CORES ---
COLOR_MAP = {
    'approved': '#00FF00',          # Verde
    'refunded': '#FFFF00',          # Amarelo
    'reversed': '#00FFFF',          # Ciano
    'denied': '#FFA500',            # Laranja
    'failed': '#FF0000',            # Vermelho
    'backend_reversed': '#800080'   # Roxo/Lilás
}

# --- 4. INTERFACE STREAMLIT ---
def run_dashboard():
    st.set_page_config(page_title="CloudWalk Color Monitor", layout="wide")
    st.title("🛡️ Monitoramento")

    if 'detectors' not in st.session_state:
        st.session_state.detectors = {}
    
    if 'chart_data_list' not in st.session_state:
        st.session_state.chart_data_list = []

    # Layout de Métricas Principais
    m_col1, m_col2, m_col3 = st.columns(3)
    placeholder_metrics = {
        'failed': m_col1.empty(),
        'denied': m_col2.empty(),
        'reversed': m_col3.empty()
    }

    st.subheader("📈 Gráfico de Transações por Status")
    placeholder_chart = st.empty()
    
    st.subheader("⚠️ Log de Incidentes Recentes")
    placeholder_table = st.empty()

    if st.button("🚀 Iniciar Monitoramento"):
        sim_time = datetime(2025, 7, 12, 13, 45, 0)
        
        while True:
            conn = get_db_connection()
            cursor = conn.cursor(dictionary=True)
            # Query UNION ALL para pegar status e códigos
            query = """
                SELECT status as chave, total_count FROM transactions_status WHERE transaction_minute = %s
                UNION ALL
                SELECT auth_code as chave, total_count FROM transactions_codes WHERE transaction_minute = %s
            """
            cursor.execute(query, (sim_time, sim_time))
            results = cursor.fetchall()
            conn.close()

            minuto_data = {'timestamp': sim_time}
            
            for res in results:
                chave, count = res['chave'], res['total_count']
                minuto_data[chave] = count
                
                if chave not in st.session_state.detectors:
                    st.session_state.detectors[chave] = AnomalyDetector(min_count_filter=5)
                
                det = st.session_state.detectors[chave]
                is_anom, score = det.is_anomaly(count)
                det.update(count)
                
               # if is_anom:
                   # if salvar_alerta_no_banco(chave, count, sim_time, score):
                        #st.toast(f"🚨 Alerta: {chave} fora do padrão!", icon="💾")
                
                if chave in placeholder_metrics:
                    placeholder_metrics[chave].metric(
                        label=f"STATUS: {chave.upper()}",
                        value=count,
                        delta=f"Z-Score: {score:.2f}" if is_anom else None,
                        delta_color="inverse"
                    )

            # --- ATUALIZAÇÃO DO GRÁFICO COM PLOTLY (PARA CORES FIXAS) ---
            st.session_state.chart_data_list.append(minuto_data)
            if len(st.session_state.chart_data_list) > 40:
                st.session_state.chart_data_list.pop(0)
            
            df_chart = pd.DataFrame(st.session_state.chart_data_list).fillna(0)
            
            # Criando o gráfico interativo com as cores desejadas
            fig = px.line(
                df_chart, 
                x='timestamp', 
                y=[c for c in df_chart.columns if c != 'timestamp'],
                color_discrete_map=COLOR_MAP, # Aplica as cores que você pediu
                title="Status das Transações em Tempo Real",
                labels={'value': 'Total de Transações', 'variable': 'Status'}
            )
            
            fig.update_layout(hovermode="x unified", legend_title_text='Status')
            placeholder_chart.plotly_chart(fig, use_container_width=True)

            # Atualiza Tabela
            placeholder_table.dataframe(fetch_recent_incidents(), use_container_width=True)
            
            sim_time += timedelta(minutes=1)
            time.sleep(0.2)

if __name__ == "__main__":
    if st.runtime.exists(): run_dashboard()
    else:
        sys.argv = ["streamlit", "run", sys.argv[0]]
        sys.exit(stcli.main())