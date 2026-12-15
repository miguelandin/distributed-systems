CREATE DATABASE IF NOT EXISTS p3_redsocial CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE p3_redsocial;

-- 1. Tabla de usuarios (con control de bloqueo temporal para Opción B)
CREATE TABLE IF NOT EXISTS usuarios (
  id INT AUTO_INCREMENT PRIMARY KEY,
  username VARCHAR(50) NOT NULL UNIQUE,
  password_hash VARCHAR(128) NOT NULL,
  salt VARCHAR(64) NOT NULL,
  intentos_fallidos INT NOT NULL DEFAULT 0,
  bloqueado_hasta DATETIME NULL
);

-- 2. Tabla de sesiones (tokens hasheados para Opción B)
CREATE TABLE IF NOT EXISTS sesiones (
  id INT AUTO_INCREMENT PRIMARY KEY,
  usuario_id INT NOT NULL,
  token_hash VARCHAR(64) NOT NULL UNIQUE,
  expira_en DATETIME NOT NULL,
  revocado BOOLEAN NOT NULL DEFAULT FALSE,
  FOREIGN KEY (usuario_id) REFERENCES usuarios(id) ON DELETE CASCADE
);

-- 3. Tabla de publicaciones
CREATE TABLE IF NOT EXISTS publicaciones (
  id INT AUTO_INCREMENT PRIMARY KEY,
  usuario_id INT NOT NULL,
  texto VARCHAR(1000) NOT NULL,
  s3_key VARCHAR(255) NULL,
  tipo_media VARCHAR(20) NULL,
  fecha TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (usuario_id) REFERENCES usuarios(id) ON DELETE CASCADE
);

-- Usuario de aplicación con acceso restringido y TLS obligatorio
CREATE USER IF NOT EXISTS 'p3app'@'%' IDENTIFIED BY 'ClaveApp_P3_2026!' REQUIRE SSL;
GRANT SELECT, INSERT, UPDATE, DELETE ON p3_redsocial.* TO 'p3app'@'%';
FLUSH PRIVILEGES;
