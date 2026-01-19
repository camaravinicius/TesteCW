import streamlit as st
import pandas as pd
import mysql.connector
import plotly.express as px
import time

##### PIMEIRO EXECUTAR O STREAMLIT - Abrir terminal: streamlit run app_web.py
## Após executar, acessar no navegador: http://localhost:8501

# Configuração da Página
st.set_page_config(page_title="CloudWalk Monitoring", layout="wide")
st.title("🚀 Real-Time Transaction Dashboard")


# Função para conectar ao banco
def get_data():
    conn = mysql.connector.connect(
        host='127.0.0.1', user='root', 
        password='senha123', database='teste_cw'
    )
    
    # Busca status (Macro)
    query_status = """
    SELECT transaction_minute, status, total_count 
    FROM transactions_status 
    ORDER BY transaction_minute DESC
    """
    df_status = pd.read_sql(query_status, conn)
    
    # Busca códigos de erro (Causa Raiz)
    query_codes = """
    SELECT auth_code, SUM(total_count) as total 
    FROM transactions_codes 
    WHERE auth_code != '00'
    GROUP BY auth_code ORDER BY total DESC
    """
    df_codes = pd.read_sql(query_codes, conn)
    
    conn.close()
    return df_status, df_codes

# --- ATUALIZAÇÃO AUTOMÁTICA ---
# Isso faz a página recarregar sozinha a cada 30 segundos sem precisar de while True
if st.button('Atualizar Agora'):
    st.rerun()

# Buscamos os dados
df_status, df_codes = get_data()

# --- Layout do Dashboard ---
# Indicadores principais (KPIs)
total_denied = df_status[df_status['status'] == 'denied']['total_count'].sum()
total_failed = df_status[df_status['status'] == 'failed']['total_count'].sum()

col1, col2, col3 = st.columns(3)
col1.metric("Status do Sistema", "ONLINE")
col2.metric("Total Negadas", int(total_denied))
col3.metric("Falhas Técnicas", int(total_failed))

st.markdown("---")

# Gráfico de Linhas
st.subheader("Linha do Tempo de Transações")
fig_line = px.line(df_status, x="transaction_minute", y="total_count", color="status",
                  color_discrete_map={"approved": "green", "denied": "red", "failed": "orange", "reversed": "blue"},
                  template="plotly_dark")
st.plotly_chart(fig_line, use_container_width=True) # Não precisa de KEY aqui agora

# Gráfico de Barras
st.subheader("Principais Motivos de Recusa (Auth Codes)")
fig_bar = px.bar(df_codes, x="auth_code", y="total", color="total", template="plotly_dark")
st.plotly_chart(fig_bar, use_container_width=True)

# --- DICIONÁRIO DE LEGENDAS (Padrão de Mercado/ISO 8583) ---
AUTH_CODES_LEGEND = {
    "00": "Aprovada (Sucesso)",
    "01": "Referir ao Emissor (Ligue para o Banco)",
    "05": "Não Autorizada (Geral)",
    "12": "Transação Inválida",
    "14": "Cartão Inválido",
    "41": "Cartão Perdido",
    "43": "Cartão Roubado",
    "51": "Saldo Insuficiente",
    "54": "Cartão Vencido",
    "57": "Transação não permitida para o cartão",
    "58": "Transação não permitida para o terminal",
    "59": "Suspeita de Fraude",
    "61": "Excede limite de saque",
    "65": "Excede frequência de saques",
    "91": "Banco Emissor Fora do Ar",
    "96": "Erro de Processamento / Sistema"
}

# --- NOVA SEÇÃO: LEGENDA DE CÓDIGOS ---
with st.expander("ℹ️ Ver Legenda de Códigos de Autorização"):
    # Criamos colunas para a legenda ficar organizada
    cols = st.columns(2)
    
    # Filtramos apenas os códigos que estão aparecendo no seu banco de dados atual
    codes_presentes = df_codes['auth_code'].unique()
    
    for i, code in enumerate(codes_presentes):
        descricao = AUTH_CODES_LEGEND.get(str(code), "Código Desconhecido")
        # Distribui entre a coluna 0 e 1
        cols[i % 2].markdown(f"**Code {code}:** {descricao}")