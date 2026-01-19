-- 2. Tabela para Visão Macro (Status das Transações)
-- Essa tabela alimenta o gráfico principal e os alertas de "failed", "denied" e "reversed"
CREATE TABLE IF NOT EXISTS transactions_status (
    id INT AUTO_INCREMENT PRIMARY KEY,
    transaction_minute DATETIME NOT NULL,
    status VARCHAR(20) NOT NULL, -- ex: approved, denied, failed, reversed
    total_count INT NOT NULL,
    -- Índice composto para acelerar a busca do Python por tempo e status
    INDEX idx_time_status (transaction_minute, status)
);

SELECT 
    DATE_FORMAT(transaction_minute, '%Y-%m-%d %H:%i:00') as timestamp_minute,
    status,
    COUNT(*) as total_count
FROM 
    transactions
WHERE 
    transaction_minute >= NOW() - INTERVAL 1 DAY
GROUP BY 
    1, 2
ORDER BY 
    1 DESC;



-- 3. Tabela para Causa Raiz (Códigos de Autorização)
-- Essa tabela é consultada quando o sistema detecta uma anomalia para saber o "porquê"
CREATE TABLE IF NOT EXISTS transactions_codes (
    id INT AUTO_INCREMENT PRIMARY KEY,
    transaction_minute DATETIME NOT NULL,
    auth_code VARCHAR(10) NOT NULL, -- usamos varchar pois alguns códigos podem ter letras ou zeros à esquerda
    total_count INT NOT NULL,
    -- Índice composto para acelerar o diagnóstico da causa raiz
    INDEX idx_time_code (transaction_minute, auth_code)
);

-- Criação da tabela de logs
CREATE TABLE IF NOT EXISTS incident_logs (
    id INT AUTO_INCREMENT PRIMARY KEY,
    timestamp DATETIME NOT NULL,
    metric VARCHAR(50),
    value INT,
    reason VARCHAR(255),
    recommendation VARCHAR(20)
);
