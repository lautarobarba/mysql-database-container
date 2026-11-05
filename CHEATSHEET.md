# Cheatsheet: bases de datos, usuarios y permisos

Consultas útiles para ver qué bases de datos hay, qué usuarios existen y qué puede hacer cada uno. Todas se ejecutan conectado como `root` (ver [Conectarse como root](README.md#conectarse-como-root)):

```bash
$ docker compose exec -it mysql_db mysql -uroot -p
Enter password: # DB_ROOT_PASSWORD
```

Reemplazar `mi_proyecto_db` y `mi_proyecto_user` por los valores reales.

> Tip: terminar una consulta con `\G` en lugar de `;` muestra cada fila en vertical. Útil cuando hay muchas columnas.

## Bases de datos

Listar todas las bases de datos:

```sql
mysql> SHOW DATABASES;
```

_`information_schema`, `mysql`, `performance_schema` y `sys` son bases de datos internas de MySQL._

Listar sólo las bases de datos de proyectos (sin las internas), con su charset y collation:

```sql
mysql> SELECT schema_name, default_character_set_name, default_collation_name
       FROM information_schema.schemata
       WHERE schema_name NOT IN ('information_schema', 'mysql', 'performance_schema', 'sys')
       ORDER BY schema_name;
```

Tamaño y cantidad de tablas de cada base de datos:

```sql
mysql> SELECT s.schema_name AS db,
              COUNT(t.table_name) AS tablas,
              ROUND(COALESCE(SUM(t.data_length + t.index_length), 0) / 1024 / 1024, 2) AS size_mb
       FROM information_schema.schemata s
       LEFT JOIN information_schema.tables t ON t.table_schema = s.schema_name
       WHERE s.schema_name NOT IN ('information_schema', 'mysql', 'performance_schema', 'sys')
       GROUP BY s.schema_name
       ORDER BY size_mb DESC;
```

Tablas de una base de datos:

```sql
mysql> SHOW TABLES FROM mi_proyecto_db;
```

Cómo se creó una base de datos:

```sql
mysql> SHOW CREATE DATABASE mi_proyecto_db;
```

## Usuarios

Listar todos los usuarios:

```sql
mysql> SELECT user, host, plugin, account_locked, password_last_changed
       FROM mysql.user
       ORDER BY user, host;
```

_`mysql.infoschema`, `mysql.session` y `mysql.sys` son usuarios internos de MySQL._

> En MySQL un usuario se identifica por `user` **y** `host`: `'app'@'%'` y `'app'@'localhost'` son dos cuentas distintas, con permisos distintos.

Ver con qué usuario estoy conectado:

```sql
mysql> SELECT CURRENT_USER();
```

## Permisos

### Permisos de un usuario

```sql
mysql> SHOW GRANTS FOR 'mi_proyecto_user'@'%';
```

Ejemplo de salida:

```
GRANT USAGE ON *.* TO `mi_proyecto_user`@`%`
GRANT ALL PRIVILEGES ON `mi_proyecto_db`.* TO `mi_proyecto_user`@`%`
```

_`USAGE ON *.*` significa "sin permisos globales": el usuario puede conectarse pero no tiene acceso a nada más allá de lo que se le otorga en las líneas siguientes._

Permisos del usuario actual:

```sql
mysql> SHOW GRANTS;
```

### Quién tiene acceso a una base de datos

Usuarios con permisos sobre una base de datos específica, con sus permisos agrupados:

```sql
mysql> SELECT grantee, GROUP_CONCAT(privilege_type ORDER BY privilege_type) AS permisos
       FROM information_schema.schema_privileges
       WHERE table_schema = 'mi_proyecto_db'
       GROUP BY grantee;
```

Mapa de todos los usuarios y las bases de datos a las que tienen acceso:

```sql
mysql> SELECT db, user, host, Select_priv, Insert_priv, Update_priv, Delete_priv,
              Create_priv, Drop_priv, Grant_priv
       FROM mysql.db
       ORDER BY db, user;
```

### Usuarios con permisos globales

Un permiso global (`ON *.*`) aplica a **todas** las bases de datos, incluidas las que se creen después. Normalmente sólo `root` y los usuarios internos deberían aparecer acá:

```sql
mysql> SELECT grantee, GROUP_CONCAT(privilege_type ORDER BY privilege_type) AS permisos
       FROM information_schema.user_privileges
       WHERE privilege_type <> 'USAGE'
       GROUP BY grantee;
```

_La lista de `root` es muy larga porque tiene todos los permisos. Si aparece otro usuario que no es interno (`mysql.*`), revisar si realmente necesita acceso global._

## Dar y quitar permisos

Todos los permisos sobre una base de datos (usuario de la aplicación dueña de esa base):

```sql
mysql> GRANT ALL PRIVILEGES ON mi_proyecto_db.* TO 'mi_proyecto_user'@'%';
```

Sólo lectura y escritura de datos, sin poder crear/modificar/borrar tablas:

```sql
mysql> GRANT SELECT, INSERT, UPDATE, DELETE ON mi_proyecto_db.* TO 'mi_proyecto_user'@'%';
```

Sólo lectura (por ejemplo para reportes o una herramienta de BI):

```sql
mysql> CREATE USER 'mi_proyecto_readonly'@'%' IDENTIFIED BY 'una_password_segura';
mysql> GRANT SELECT ON mi_proyecto_db.* TO 'mi_proyecto_readonly'@'%';
```

Quitar permisos:

```sql
mysql> REVOKE INSERT, UPDATE, DELETE ON mi_proyecto_db.* FROM 'mi_proyecto_user'@'%';
mysql> REVOKE ALL PRIVILEGES ON mi_proyecto_db.* FROM 'mi_proyecto_user'@'%';
```

_`GRANT` y `REVOKE` aplican inmediatamente; no hace falta `FLUSH PRIVILEGES`. Las conexiones ya abiertas del usuario pueden mantener algunos permisos hasta reconectarse._

Bloquear / desbloquear un usuario sin borrarlo:

```sql
mysql> ALTER USER 'mi_proyecto_user'@'%' ACCOUNT LOCK;
mysql> ALTER USER 'mi_proyecto_user'@'%' ACCOUNT UNLOCK;
```

## Conexiones activas

Quién está conectado ahora y a qué base de datos:

```sql
mysql> SELECT id, user, host, db, command, time, state
       FROM information_schema.processlist
       ORDER BY user;
```

Cortar una conexión (usar el `id` de la consulta anterior):

```sql
mysql> KILL 123;
```

## Ejecutar consultas sin entrar a la consola

Útil para chequeos rápidos o scripts. Usa la contraseña de `root` que ya tiene el contenedor:

```bash
$ docker compose exec mysql_db sh -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" -e "SHOW DATABASES;"'
$ docker compose exec mysql_db sh -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" -e "SELECT user, host FROM mysql.user ORDER BY user;"'
$ docker compose exec mysql_db sh -c "mysql -uroot -p\"\$MYSQL_ROOT_PASSWORD\" -e \"SHOW GRANTS FOR 'mi_proyecto_user'@'%';\""
```

_MySQL muestra el aviso `Using a password on the command line interface can be insecure`; se puede ignorar en este caso porque el comando corre dentro del contenedor._
