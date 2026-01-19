CREATE TABLE checkout_1 (
	id int primary key auto_increment,
    sale_hour VARCHAR(3),
    sales_today INT,
    sales_yesterday INT,
    same_day_last_week int,
    avg_last_week DECIMAL(5,3),
    avg_last_month DECIMAL(5,3)
);

select * from checkout_1;

/*
No 'checkout_1' na coluna same_day_last_week de 07h às 09h há uma anomalia de vendas, 
isso pode ter acontecido por: promoções não mapeadas, possível duplicidade de transações, 
Falha de conciliação ou processamento no POS 
Query abaixo para essa análise
*/
############################################################################
SELECT 
    sale_hour,
    sales_today,
    sales_yesterday,
    same_day_last_week,
    -- Diferença absoluta entre hoje e o mesmo dia da semana passada
    (sales_today - same_day_last_week) AS delta_nominal,
    -- Percentual de queda em relação à semana passada
    ROUND(
        ((sales_today - same_day_last_week) / NULLIF(same_day_last_week, 0)) * 100, 
        2
    ) AS variacao_percentual,
    -- Identificação de causa provável
    CASE 
        WHEN same_day_last_week > (avg_last_month * 3) THEN 'Possível Promoção ou Duplicidade no Passado'
        WHEN sales_today = 0 AND same_day_last_week > 10 THEN 'Possível Falha de Conciliação/POS Hoje'
        ELSE 'Oscilação Normal'
    END AS hipotese_diagnostica
FROM checkout_1
Where sale_hour IN ('07h', '08h', '09h')
ORDER BY sale_hour ASC;
############################################################################


CREATE TABLE checkout_2 (
	id int primary key auto_increment,
    sale_hour VARCHAR(3),
    sales_today INT,
    sales_yesterday INT,
    same_day_last_week int,
    avg_last_week DECIMAL,
    avg_last_month DECIMAL,
    constraint FK_checkout_1 foreign key(id) references checkout_1(id)
);

select * from checkout_2 order by 2 asc;

/*
Em 'checkout_2' na coluna Today de 15h às 17h não há transações de vendas, 
o que indica uma possível indisponibilidade de serviço, transações não foram 
devidamente registradas ou manutenção
Query abaixo para análise
*/
############################################################################
SELECT 
    sale_hour,
    sales_today,
    avg_last_month,
    -- Calcula a perda estimada baseada na média mensal
    (avg_last_month - sales_today) AS checkout_loss_estimate,
    -- Define o diagnóstico baseado no comportamento do dado
    CASE 
        WHEN sales_today = 0 AND avg_last_month > 0 THEN '🚨 INDISPONIBILIDADE TOTAL (Outage)'
        WHEN sales_today < (avg_last_month * 0.3) THEN '⚠️ INSTABILIDADE CRÍTICA'
        ELSE '✅ OPERAÇÃO NORMAL'
    END AS status_do_servico
FROM checkout_2
 WHERE CAST(REPLACE(sale_hour, 'h', '') AS UNSIGNED) BETWEEN 15 AND 17
ORDER BY sale_hour ASC;
############################################################################

-- Query Detecção de Erro de Formatação/Cálculo
SELECT 
    sale_hour,
    avg_last_week,
    avg_last_month,
    -- Calcula a razão entre a média da semana e do mês
    ROUND((avg_last_week / NULLIF(avg_last_month, 0)), 2) AS desvio_fator,
    -- Diagnóstico automático baseado no desvio
    CASE 
        WHEN avg_last_week > (avg_last_month * 1000) THEN '🚨 ERRO DE FORMATAÇÃO (Provável vírgula perdida)'
        WHEN avg_last_week > (avg_last_month * 2) THEN '⚠️ POSSÍVEL DUPLICIDADE NO HISTÓRICO'
        ELSE '✅ DADO CONSISTENTE'
    END AS diagnostico_integridade
FROM checkout_2
  WHERE sale_hour = '15h'
ORDER BY sale_hour ASC;

-- Query de limpeza
select * from checkout_2;
SELECT 
    sale_hour,
    sales_today,
    -- Se o valor for absurdamente alto, substitui pela média mensal para não estragar o gráfico
    CASE 
        WHEN avg_last_week > 1000 THEN avg_last_month 
        ELSE avg_last_week 
    END AS avg_last_week_corrected
FROM checkout_2;

-- Objetivo da query
/*Comparar o valor atual com médias históricas
Identificar desvios absolutos
Facilitar a criação de regras de alerta
*/
SELECT
    sale_hour,
    sales_today,
    avg_last_week,
    avg_last_month,
    (sales_today - avg_last_week) AS diff_week,
    (sales_today - avg_last_month) AS diff_month
FROM checkout_1
ORDER BY sale_hour;


CREATE TABLE operational_intelligence_transactions (
    id int primary key auto_increment,      -- Identificador único para cada linha
    day DATE NOT NULL,                  -- Data da transação
    entity VARCHAR(10),                 -- PF ou PJ
    product VARCHAR(50),                -- pix, pos, link, tap, etc.
    price_tier VARCHAR(50),             -- normal, intermediary, aggressive, etc.
    anticipation_method VARCHAR(100),   -- Pix, D1Anticipation, D0/Nitro, etc.
    nitro_or_d0 VARCHAR(50),            -- Nitro Anticipation ou Vazio
    payment_method VARCHAR(20),         -- credit, debit, uninformed
    installments INT,                   -- Número de parcelas
    amount_transacted DECIMAL(15, 2),   -- Valor financeiro (ex: 17890282.20)
    quantity_transactions INT,          -- Quantidade de transações no agrupamento
    quantity_of_merchants INT           -- Quantidade de lojistas no agrupamento
);


-- CRIAÇÃO DA TABELA TRANSACTIONS
-- Depois houve a importação dos dados dos aquivos transactions_1 e transactions_2
CREATE TABLE transactions (
    transaction_minute TIME, -- utilizado o tipo TIME, pois no arquivo tem somente o formato em hora
    status VARCHAR(20),
    total_transactions INT
);

-- planilhas transaction 1 e 2 foram importadas e mapeadas para o banco
-- VERIFICAÇÃO
select count(*) from transactions; -- validar os registros importados, 8178 
-- alter table transactions modify column transaction_minute time;


select 
	min(transaction_minute),
    max(transaction_minute)
from transactions;

/* 
Essas queries mostram:
1 - Volume total
2 - Status existentes
3 - Janela temporal dos dados
*/


-- DISTRIBUIÇÃO POR STATUS
/*
Análise para saber:
1 - Qual status domina (normalmente approved)
2 - Se failed, denied, failed, refunded, processing, back_reversed ou reversed são minoritários
3 - Se algum status já parece alto demais
*/
select status, sum(total_transactions) as total
from transactions
group by status
order by status desc;



-- ANÁLISE POR MINUTO
/*
Observar:
1 - Picos repentinos
2 - Sequências de falhas
3 - Minutos sem transações
*/
select transaction_minute, status, total_transactions
from transactions
order by transaction_minute, status;


-- VISÃO AGREGADA POR MINUTO
/*
Query:
1 - Consolida tudo em uma linha por minuto
2 - Facilita gráficos
3 - Facilita regras de alerta
*/
select transaction_minute,
	sum(case when status = 'approved' then total_transactions else 0 end) as approved,
    sum(case when status = 'failed' then total_transactions else 0 end) as failed,
    sum(case when status = 'denied' then total_transactions else 0 end) as denied,
    sum(case when status = 'reversed' then total_transactions else 0 end) as reversed,
    sum(case when status = 'refunded' then total_transactions else 0 end) as refunded,
    sum(case when status = 'processing' then total_transactions else 0 end) as processing,
    sum(case when status = 'back_reversed' then total_transactions else 0 end) as back_reversed,
    sum(total_transactions) as total
from transactions
group by transaction_minute
order by transaction_minute;


-- CRIAR VIEW PARA CORE DE MONITORAMENTO
create view transactions_per_minute as
	select transaction_minute,
	sum(case when status = 'approved'  then total_transactions else 0 end) as approved,
    sum(case when status = 'failed' then total_transactions else 0 end) as failed,
    sum(case when status = 'denied' then total_transactions else 0 end) as denied,
    sum(case when status = 'reversed' then total_transactions else 0 end) as reversed,
    sum(total_transactions) as total
from transactions
group by transaction_minute;


-- Criar baseline com média e desvio padrão
CREATE OR REPLACE VIEW baseline AS
SELECT
    AVG(status = 'failed')   AS failed_avg, -- média de falha
    STDDEV('failed') AS failed_std, -- STDDEV calcula o desvio padrão de um conjunto de valores numéricos em uma coluna, medindo a dispersão ou variação desses dados em relação à sua média
    AVG(status = 'denied')   AS denied_avg, -- média de negados
    STDDEV('denied') AS denied_std,
    AVG(status = 'reversed') AS reversed_avg, -- média de revertidos 
    STDDEV('reversed') AS reversed_std
FROM transactions;

select * from baseline;
select avg(status = 'failed') from transactions;
select * from transactions limit 500;
  
-- Definir limite “normal”
/* Aqui tive que criar a view formatada para o decimal, pois a função agregada STDDEV é por padrão DOUBLE
Mais a frente vou precisar comparar os tipos de dados e tem que ser os mesmos*/
CREATE OR REPLACE VIEW baseline_limits AS
SELECT
    cast(failed_avg as decimal(5,3)) + (3 * cast(failed_std as decimal(5,3)))   AS failed_limit,
    cast(denied_avg as decimal(5,3)) + (3 * cast(denied_std as decimal(5,3)))   AS denied_limit,
    cast(reversed_avg as decimal(5,3)) + (3 * cast(reversed_std as decimal(5,3))) AS reversed_limit
FROM baseline;


-- Aplicar alerta
SELECT
    t.transaction_minute,
    t.failed,
    t.denied,
    t.reversed,
    CASE
        WHEN t.failed  > b.failed_limit   THEN 'FAILED_ABOVE_NORMAL'
        WHEN t.denied  > b.denied_limit   THEN 'DENIED_ABOVE_NORMAL'
        WHEN t.reversed > b.reversed_limit THEN 'REVERSED_ABOVE_NORMAL'
        ELSE 'OK'
    END AS alert_status
FROM transactions_per_minute t
CROSS JOIN baseline_limits b;

select * from transactions limit 500;


-- Regra de alerta — FAILED acima do normal
SELECT
    t.transaction_minute,
    t.failed,
    b.failed_limit,
    CASE 
        WHEN t.failed > b.failed_limit THEN 'ALERT'
        ELSE 'OK'
    END AS failed_alert
FROM transactions_per_minute t
CROSS JOIN baseline_limits b;


-- Regra de alerta — DENIED acima do normal
SELECT
    t.transaction_minute,
    t.denied,
    b.denied_limit,
    CASE 
        WHEN t.denied > b.denied_limit THEN 'ALERT'
        ELSE 'OK'
    END AS denied_alert
FROM transactions_per_minute t
CROSS JOIN baseline_limits b;


-- Regra de alerta — REVERSED acima do normal
SELECT
    t.transaction_minute,
    t.reversed,
    b.reversed_limit,
    CASE 
        WHEN t.reversed > b.reversed_limit THEN 'ALERT'
        ELSE 'OK'
    END AS reversed_alert
FROM transactions_per_minute t
CROSS JOIN baseline_limits b;


-- Classificação de severidade (diferencial)
SELECT
    t.transaction_minute,
    t.failed,
    t.denied,
    t.reversed,
    (
        (t.failed / (b.failed_limit + 1)) +
        (t.denied / (b.denied_limit + 1)) +
        (t.reversed / (b.reversed_limit + 1))
    ) AS anomaly_score,
    CASE
        WHEN (
            (t.failed / (b.failed_limit + 1)) +
            (t.denied / (b.denied_limit + 1)) +
            (t.reversed / (b.reversed_limit + 1))
        ) > 5 THEN 'CRITICAL'
        WHEN (
			(t.failed / (b.failed_limit + 1)) +
            (t.denied / (b.denied_limit + 1)) +
            (t.reversed / (b.reversed_limit + 1))
		) > 3 THEN 'HIGH'
        WHEN (
			(t.failed / (b.failed_limit + 1)) +
            (t.denied / (b.denied_limit + 1)) +
            (t.reversed / (b.reversed_limit + 1))
		) > 2 THEN 'MEDIUM'
        ELSE 'LOW'
    END AS severity
FROM transactions_per_minute t
CROSS JOIN baseline_limits b;

-- Automação de alertas
CREATE TABLE alerts (
    id INT AUTO_INCREMENT PRIMARY KEY,
    transaction_minute DATETIME,
    status_type VARCHAR(20),
    observed_value INT,
    threshold_value INT,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);
alter table alerts modify column transaction_minute TIME;
alter table alerts modify column observed_value DECIMAL;
alter table alerts modify column threshold_value DECIMAL;
alter table alerts modify column threshold_value DECIMAL;

-- Inserir alertas automaticamente - Utilizar o baseline_limits
INSERT INTO alerts (transaction_minute, status_type, observed_value, threshold_value)
SELECT
    t.transaction_minute,
    'REVERSED',
    cast(t.reversed as decimal(7,3)),
    cast(b.reversed_limit as decimal(7,3))
FROM transactions_per_minute t
CROSS JOIN baseline_limits b
WHERE cast(t.reversed as decimal(7,3)) > cast(b.reversed_limit as decimal(7,3));

describe alerts;
describe transactions_per_minute;
describe baseline_limits;

select * from baseline_limits;
select * from transactions_per_minute;

ALTER TABLE baseline_limits
MODIFY failed_limit decimal(32,0),
MODIFY denied_limit decimal(32,0),
MODIFY reversed_limit decimal(32,0);

ALTER TABLE alerts
MODIFY observed_value decimal(32,0),
MODIFY threshold_value decimal(32,0);

-- Automatizar execução (Scheduler)
SET GLOBAL event_scheduler = ON;

-- Criar evento automático:
DELIMITER $$
CREATE EVENT evt_generate_alerts
ON SCHEDULE EVERY 5 MINUTE
DO
BEGIN
    INSERT INTO alerts (transaction_minute, status_type, observed_value, threshold_value)
    SELECT
        t.transaction_minute,
        'FAILED',
        t.failed,
        b.failed_limit
    FROM transactions_per_minute t
    CROSS JOIN baseline_limits b
    WHERE t.failed > b.failed_limit;
END$$
DELIMITER ;

SHOW VARIABLES LIKE 'event_scheduler';
SHOW EVENTS;

-- Endpoint para exposição dos alertas
-- Query SQL usada pelo endpoint
SELECT
    transaction_minute,
    status_type,
    observed_value,
    threshold_value,
    created_at
FROM alerts
WHERE created_at >= NOW() - INTERVAL 60 MINUTE
ORDER BY created_at DESC;


    INSERT INTO alerts (transaction_minute, status_type, observed_value, threshold_value)
    SELECT
        t.transaction_minute,
        'FAILED',
        t.failed,
        b.failed_limit
    FROM transactions_per_minute t
    CROSS JOIN baseline_limits b
    WHERE t.failed > b.failed_limit;