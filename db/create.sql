CREATE DATABASE IF NOT EXISTS auth_db;
CREATE DATABASE IF NOT EXISTS catalogo_db;
CREATE DATABASE IF NOT EXISTS financiamiento_db;
CREATE DATABASE IF NOT EXISTS contenido_db;
CREATE DATABASE IF NOT EXISTS notificaciones_db;

CREATE USER IF NOT EXISTS 'auth_user'@'%' IDENTIFIED BY 'auth_pass_2026';
CREATE USER IF NOT EXISTS 'catalogo_user'@'%' IDENTIFIED BY 'catalogo_pass_2026';
CREATE USER IF NOT EXISTS 'financiamiento_user'@'%' IDENTIFIED BY 'financiamiento_pass_2026';
CREATE USER IF NOT EXISTS 'contenido_user'@'%' IDENTIFIED BY 'contenido_pass_2026';
CREATE USER IF NOT EXISTS 'notificaciones_user'@'%' IDENTIFIED BY 'notificaciones_pass_2026';

GRANT ALL PRIVILEGES ON auth_db.* TO 'auth_user'@'%';
GRANT ALL PRIVILEGES ON catalogo_db.* TO 'catalogo_user'@'%';
GRANT ALL PRIVILEGES ON financiamiento_db.* TO 'financiamiento_user'@'%';
GRANT ALL PRIVILEGES ON contenido_db.* TO 'contenido_user'@'%';
GRANT ALL PRIVILEGES ON notificaciones_db.* TO 'notificaciones_user'@'%';

FLUSH PRIVILEGES;
