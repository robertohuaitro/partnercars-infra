#!/bin/bash
mysql -uroot -p"${MYSQL_ROOT_PASSWORD}" <<SQL
CREATE DATABASE IF NOT EXISTS auth_db;
CREATE DATABASE IF NOT EXISTS catalogo_db;
CREATE DATABASE IF NOT EXISTS financiamiento_db;
CREATE DATABASE IF NOT EXISTS contenido_db;
CREATE DATABASE IF NOT EXISTS notificaciones_db;

CREATE USER IF NOT EXISTS 'auth_user'@'%' IDENTIFIED BY '${AUTH_DB_PASSWORD}';
CREATE USER IF NOT EXISTS 'catalogo_user'@'%' IDENTIFIED BY '${CATALOGO_DB_PASSWORD}';
CREATE USER IF NOT EXISTS 'financiamiento_user'@'%' IDENTIFIED BY '${FINANCIAMIENTO_DB_PASSWORD}';
CREATE USER IF NOT EXISTS 'contenido_user'@'%' IDENTIFIED BY '${CONTENIDO_DB_PASSWORD}';
CREATE USER IF NOT EXISTS 'notificaciones_user'@'%' IDENTIFIED BY '${NOTIFICACIONES_DB_PASSWORD}';

GRANT ALL PRIVILEGES ON auth_db.* TO 'auth_user'@'%';
GRANT ALL PRIVILEGES ON catalogo_db.* TO 'catalogo_user'@'%';
GRANT ALL PRIVILEGES ON financiamiento_db.* TO 'financiamiento_user'@'%';
GRANT ALL PRIVILEGES ON contenido_db.* TO 'contenido_user'@'%';
GRANT ALL PRIVILEGES ON notificaciones_db.* TO 'notificaciones_user'@'%';

FLUSH PRIVILEGES;
SQL
