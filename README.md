# partnercars-infra

Infraestructura de **PartnerCars**: el entorno local con Docker Compose, el clúster Docker Swarm, los recursos de
AWS como código (CloudFormation) y el pipeline que los provisiona y despliega.

Forma parte de la Evaluación Parcial 3 de *JVY0101 — Java: Diseño y Construcción de Soluciones Nativas en Nube*
(DUOC UC).

## Arquitectura

```
                      Cliente (Postman, navegador, Lambda)
                                    │ HTTPS
                                    ▼
          ┌──────────── Amazon API Gateway (HTTP API) ─────────────┐
          │  throttling · agrega la cabecera secreta X-Origin-Verify │
          └────────────────────────────┬───────────────────────────┘
                                       │ HTTP :80
                                       ▼
 ┌─────────────────── Docker Swarm en 3 EC2 (1 manager + 2 workers) ───────────────────┐
 │  edge (nginx, 2 réplicas): único puerto publicado; responde 403 sin la cabecera       │
 │    ├─► auth            :8181  ┐                                                       │
 │    ├─► catalogo        :8182  │  red overlay "backend", 2 réplicas por servicio,      │
 │    ├─► financiamiento  :8183  │  repartidas entre los workers                         │
 │    ├─► contenido       :8184  │                                                       │
 │    └─► notificaciones  :8185  ┘ ── SMTP ──► mailpit (bandeja de pruebas, :8025)       │
 │  mysql (manager): las 5 bases, con volumen                                            │
 └──────────────────────┬────────────────────────────────────────────────────────────────┘
                        │ publica SOLICITUD_CREADA
                        ▼
        Amazon SQS "partnercars-solicitudes" ── 3 fallos ──► DLQ
                        │
                        ▼
        AWS Lambda "partnercars-evaluador" ── vuelve a entrar por el API Gateway
```

Imágenes en **Amazon ECR**, CI/CD en **GitHub Actions** y logs de la Lambda en **CloudWatch**.

## Repositorios del sistema

Los 7 repositorios se clonan lado a lado, porque el compose construye desde `../<servicio>`:

| Repositorio | Contenido |
|---|---|
| [auth-service](https://github.com/robertohuaitro/auth-service) | Usuarios, roles y login con JWT (8181) |
| [catalogo-service](https://github.com/robertohuaitro/catalogo-service) | Marcas, vehículos e imágenes (8182) |
| [financiamiento-service](https://github.com/robertohuaitro/financiamiento-service) | Entidades financieras y solicitudes de crédito (8183); productor de la cola |
| [contenido-service](https://github.com/robertohuaitro/contenido-service) | Asesores, testimonios y preguntas frecuentes (8184) |
| [notificaciones-service](https://github.com/robertohuaitro/notificaciones-service) | Plantillas y envío de correos (8185) |
| **partnercars-infra** (este) | Compose, Swarm, CloudFormation, scripts y pipeline de infraestructura |
| [partnercars-evaluador](https://github.com/robertohuaitro/partnercars-evaluador) | Función Lambda que consume la cola |

Cada servicio trae su `Dockerfile`, su `infra/ecr.yml` y su pipeline `.github/workflows/ci-cd.yml`.

## Estructura

```
partnercars-infra/
├── docker-compose.yml          entorno local: MySQL, Mailpit y los 5 servicios construidos desde sus repos
├── docker-stack.yml            el mismo sistema adaptado a Swarm: réplicas, rolling update, límites, overlay
├── edge/default.conf.template  nginx: enruta por ruta a cada servicio y exige la cabecera del gateway
├── db/
│   ├── create.sql              bases y usuarios del entorno local (claves de desarrollo)
│   └── crear-bases.sh          bases y usuarios del Swarm (claves desde variables)
├── swarm/
│   ├── init-manager.sh         inicia el Swarm en el manager
│   ├── unir-nodo.sh            agrega un worker o un manager
│   └── sacar-nodo.sh           saca un nodo sin cortar el servicio
├── aws/
│   ├── cluster.yml             security group, 3 EC2 con Docker y Elastic IP del manager
│   ├── mensajeria.yml          cola SQS de solicitudes y su DLQ
│   └── api.yml                 API Gateway HTTP con cabecera secreta y throttling
├── scripts/
│   ├── configurar-secretos.sh  carga en GitHub los secretos y las credenciales del lab
│   └── sembrar.sh              datos iniciales por la API (sin duplicar)
├── e2e/
│   └── PartnerCars-E2E.postman_collection.json  prueba de extremo a extremo por el API Gateway
└── .github/workflows/infra.yml validar → provisionar → desplegar stack → configurar
```

## 1. Entorno local con Docker Compose

Requisitos: Docker Desktop y los 5 repositorios de servicios clonados junto a este.

```bash
docker compose up -d --build
docker compose ps
```

Cada servicio se construye con su Dockerfile multietapa y espera a que MySQL esté sano
(`depends_on: condition: service_healthy`). Al primer arranque, MySQL ejecuta `db/create.sql` y crea las 5 bases.
A los servicios solo se les cambia `DB_URL`: dentro de la red de Docker la base se llama `mysql`, no `localhost`;
el resto usa los valores de desarrollo de cada `application.properties`.

| Servicio | URL |
|---|---|
| auth, catálogo, financiamiento, contenido, notificaciones | `http://localhost:8181` … `8185` |
| Salud de cada uno | `http://localhost:818X/actuator/health` |
| Bandeja de Mailpit | http://localhost:8025 |

Las colecciones Postman de cada servicio (carpeta `postman/` de su repo) están pensadas para una base recién
creada: `docker compose down -v` la deja vacía.

## 2. Docker Swarm

### Compose local frente a stack de Swarm

| | `docker-compose.yml` | `docker-stack.yml` |
|---|---|---|
| Se usa con | `docker compose up` | `docker stack deploy` |
| Imágenes | Las construye (`build:`) | Las descarga del registro (ECR) |
| Réplicas, rolling update, rollback, límites | No | Sí, en `deploy:` |
| Red | bridge, un host | overlay, varios hosts |
| Base de datos | Contenedor con claves de desarrollo | Servicio fijado al manager, con volumen y claves desde secretos |
| Entrada | Un puerto por servicio | Solo el edge (80) y Mailpit (8025) |
| Credenciales | Valores de desarrollo | Variables obligatorias (`${VAR:?}`): si falta una, el despliegue se detiene |

### Probar el stack en un Swarm local de un nodo

Con el compose detenido (usa los mismos puertos) y las imágenes `:local` ya construidas:

```bash
docker compose down
docker swarm init
export ORIGIN_SECRET=secreto-local JWT_SECRET=$(openssl rand -hex 32) ADMIN_PASSWORD='Admin2026!' \
  MYSQL_ROOT_PASSWORD=root_local AUTH_DB_PASSWORD=auth_local CATALOGO_DB_PASSWORD=catalogo_local \
  FINANCIAMIENTO_DB_PASSWORD=financiamiento_local CONTENIDO_DB_PASSWORD=contenido_local \
  NOTIFICACIONES_DB_PASSWORD=notificaciones_local TAG=local ROL_SERVICIOS=manager
docker stack deploy -c docker-stack.yml partnercars
docker stack services partnercars
curl -H "X-Origin-Verify: secreto-local" http://localhost/vehiculos
curl -i http://localhost/vehiculos
```

La primera llamada responde 200; la segunda, 403. `ROL_SERVICIOS=manager` deja correr los servicios en el
único nodo; en AWS van solo a los workers. Para terminar: `docker stack rm partnercars` y `docker swarm leave --force`.

### Qué define el stack

- **Réplicas y reparto:** 2 réplicas por servicio, solo en los workers (`node.role == worker`); MySQL fijo en el
  manager, con su volumen.
- **Despliegue sin caída:** `order: start-first` levanta la réplica nueva antes de bajar la vieja, una a la vez,
  y Swarm espera a que su healthcheck pase. Si la réplica nueva no llega a estar sana, o falla durante el primer
  minuto (`monitor: 60s`), `failure_action: rollback` vuelve a la versión anterior.
- **Salud:** el `HEALTHCHECK` de cada imagen consulta `/actuator/health`; en el stack se da `start_period: 180s`
  porque la JVM con 0,5 CPU arranca más lento.
- **Recursos:** 0,5 CPU y 512 MB por réplica, con 256 MB reservados: Swarm reparte las tareas según las reservas.
- **Configs versionadas:** las configs de Swarm no se pueden modificar, así que su nombre lleva el hash del
  archivo (`partnercars_edge_<hash>`) y un cambio crea una config nueva.

## 3. Clúster en AWS (Learner Lab)

En Academy no se pueden crear roles: las EC2 usan el perfil `LabInstanceProfile` y la Lambda el rol `LabRole`.
Las credenciales cambian en cada sesión del lab.

### Primera vez

1. *Start Lab* → *AWS Details* → *AWS CLI: Show*: copia el bloque en `~/.aws/credentials`. Descarga
   `labsuser.pem` en `~/.ssh/` con `chmod 400`.
2. Carga los secretos permanentes y las credenciales en los 7 repos (pide la clave del usuario admin de AWS):
   ```bash
   scripts/configurar-secretos.sh inicial
   ```
3. Corre el workflow **Infraestructura** (push a `main` o *Run workflow*): crea las EC2, la cola y el gateway.
   Como el Swarm aún no existe, el despliegue del stack queda en espera con un aviso.
4. Forma el Swarm con las IP que muestra el resumen del workflow:
   ```bash
   swarm/init-manager.sh <ManagerIpPublica>
   swarm/unir-nodo.sh <ManagerIpPublica> <Worker1IpPrivada>
   swarm/unir-nodo.sh <ManagerIpPublica> <Worker2IpPrivada>
   ```
5. Corre el pipeline de los 5 servicios (push a `main` de cada uno): publican sus imágenes en ECR.
6. Vuelve a correr **Infraestructura**: despliega el stack y siembra los datos iniciales.
7. Deja la URL del gateway en el repo de la Lambda: `scripts/configurar-secretos.sh api <ApiUrl>`.

### En cada sesión del lab

*Start Lab*, actualiza `~/.aws/credentials` y corre `scripts/configurar-secretos.sh`. Las EC2 vuelven a arrancar
con la misma Elastic IP y el Swarm se rearma solo, porque cada nodo se anunció con su IP privada, que no cambia.

### Administrar los nodos

| Acción | Cómo |
|---|---|
| Crear un nodo nuevo | `aws ec2 run-instances --launch-template LaunchTemplateName=partnercars-nodo --instance-type t3.medium --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=partnercars-worker-3}]'` |
| Agregar un worker | `swarm/unir-nodo.sh <ManagerIpPublica> <ip-privada-del-nodo>` |
| Agregar un manager | `swarm/unir-nodo.sh <ManagerIpPublica> <ip-privada-del-nodo> manager`, o `docker node promote <nombre>` sobre un worker |
| Sacar un nodo | `swarm/sacar-nodo.sh <ManagerIpPublica> <nombre> <ip-privada>`: lo drena (Swarm mueve sus tareas), lo saca del Swarm y lo borra de la lista |
| Ver los nodos | `docker node ls` en el manager |

Los managers conviene tenerlos en número impar: con 3, el clúster sigue funcionando si cae uno (quórum de Raft).
Aquí hay 1 por costo; en producción irían 3.

### Escalar y revertir

Desde el manager (`ssh -i ~/.ssh/labsuser.pem ec2-user@<ManagerIpPublica>`):

```bash
docker stack services partnercars
docker service scale partnercars_catalogo=4
docker service ps partnercars_catalogo
docker service rollback partnercars_auth
```

Carga de prueba mientras se escala: `hey -z 30s -c 50 <ApiUrl>/vehiculos`.

## 4. Pipelines CI/CD

### Infraestructura (`.github/workflows/infra.yml`)

| Etapa | Qué hace |
|---|---|
| validar | `cfn-lint` sobre las plantillas, `docker stack config` sobre el stack, `nginx -t` sobre el edge y `shellcheck` sobre los scripts |
| provisionar | `aws cloudformation deploy` de `cluster.yml`, `mensajeria.yml` y `api.yml`. Es idempotente: si no hay cambios, no toca nada |
| desplegar-stack | Abre el puerto 22 solo para la IP del runner, despliega el stack en el manager por SSH con las claves desde los secretos, espera que todos los servicios estén N/N y cierra el puerto |
| configurar | Siembra por la API la plantilla `SOLICITUD_EVALUADA`, una entidad financiera, una marca y dos vehículos, sin duplicar si se repite |

### Microservicios (`.github/workflows/ci-cd.yml` en cada servicio)

| Etapa | Qué hace |
|---|---|
| build-test | `./mvnw verify`: compila y corre los tests de integración con H2; los reportes quedan como artefacto |
| imagen | Asegura el repositorio en ECR (`infra/ecr.yml`, escaneo al publicar y retención de 10 imágenes) y publica la imagen con el SHA del commit y `latest` |
| desplegar | Abre el 22 solo para el runner y hace `docker service update` (rolling update). Comprueba que la imagen en ejecución sea la del SHA: si Swarm revirtió, falla |
| prueba-humo | Llama al servicio a través del API Gateway y exige el código esperado |

En `develop` y en los pull request corre solo **build-test** (integración continua); en `main`, todo
(despliegue continuo). **Trazabilidad:** el tag de cada imagen es el SHA del commit, así que
`docker service inspect` dice exactamente qué commit corre en producción, y los despliegues quedan registrados
en el environment `produccion` de cada repo.

### Secretos y variables

| Dónde | Nombre | Origen |
|---|---|---|
| Los 7 repos | `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN` | Sesión del lab; se renuevan con `configurar-secretos.sh` |
| 5 servicios e infra | `SWARM_SSH_KEY` | `labsuser.pem` |
| infra | `ORIGIN_SECRET`, `JWT_SECRET`, `MYSQL_ROOT_PASSWORD`, `*_DB_PASSWORD` | Generados al azar una vez |
| infra y evaluador | `ADMIN_PASSWORD` | La eliges tú; es distinta de la de desarrollo |
| infra (variable) | `MI_IP` | Tu IP pública, para SSH y Mailpit |
| evaluador (variable) | `API_URL` | Salida de `partnercars-api` |

Las direcciones del clúster (Elastic IP, security group, URL de la cola y del gateway) no se copian a mano: cada
pipeline las lee de las salidas de CloudFormation.

## 5. Cola de solicitudes (SQS)

**Requerimiento:** pre-evaluar automáticamente cada solicitud de financiamiento sin hacer esperar al cliente.
`financiamiento-service` guarda la solicitud como `PENDIENTE`, responde 201 y, después del commit, publica el
evento `SOLICITUD_CREADA` en `partnercars-solicitudes`. La Lambda de `partnercars-evaluador` lo consume, consulta
el vehículo, aplica la regla, cambia el estado de la solicitud y pide a `notificaciones` el correo para el cliente.

- **Asíncrono:** la evaluación depende de otros servicios y puede tardar o fallar; el cliente no la espera.
- **Reintentos y DLQ:** si la Lambda falla, el mensaje vuelve a la cola; al tercer intento pasa a
  `partnercars-solicitudes-dlq` para revisarlo, sin perderse.
- **Visibility timeout de 180 s:** seis veces el timeout de la Lambda (30 s), para que un mensaje en proceso no se
  entregue dos veces.
- El productor solo publica en AWS (`SQS_ENABLED=true` en el stack); en local escribe el evento en el log.

## 6. Prueba de extremo a extremo y de carga

La colección `e2e/PartnerCars-E2E.postman_collection.json` recorre el sistema completo por el API Gateway. Antes de
correrla con el Collection Runner, completa sus variables `baseUrl` (salida `ApiUrl`), `adminPassword` e
`ipCluster` (salida `ManagerIpPublica`).

| Paso | Qué comprueba |
|---|---|
| Login, vehículo `DISPONIBLE` y entidad | auth, catálogo y financiamiento responden por el gateway |
| Solicitud con pie del 30 % | financiamiento responde 201 `PENDIENTE` y publica en la cola |
| Consulta tras unos segundos | La Lambda la evaluó: `EN_EVALUACION` |
| Notificaciones del cliente | La Lambda pidió el correo: notificación `ENVIADA` y el correo en Mailpit |
| Solicitud con pie del 5 % | La Lambda la dejó `RECHAZADA` |
| Protección del backend | 401 sin token y 403 directo a la IP del clúster |

Escenarios de carga para comparar (con `hey` desde tu máquina):

```bash
hey -z 30s -c 20 <ApiUrl>/vehiculos
docker service scale partnercars_catalogo=4
hey -z 30s -c 50 <ApiUrl>/vehiculos
docker service scale partnercars_catalogo=2
```

`hey` informa el promedio, los percentiles y los códigos de respuesta: con más réplicas, la misma carga debe
responder igual o mejor y sin 5xx. Para la cola, crear varias solicitudes seguidas muestra cómo SQS las absorbe y
la Lambda las procesa en lotes; las métricas quedan en CloudWatch.

## 7. Protección del backend

- El **API Gateway** es la única entrada. Agrega la cabecera `X-Origin-Verify` con un valor secreto, y el edge
  responde **403** a lo que llegue sin ella: llamar directo a la IP del clúster no sirve.
- **Throttling:** 500 peticiones por segundo (ráfagas de 1000) en todo el API. La ruta
  `GET /preguntas-frecuentes` está limitada a 2 por segundo para demostrar el **429**.
- **JWT:** cada servicio valida el token; sin token responde **401**, y con un rol insuficiente, **403**.
- **Red:** solo el edge (80) y Mailpit (8025, únicamente desde `MI_IP`) publican puertos. MySQL y los servicios
  viven en la red overlay. El SSH (22) se abre solo para `MI_IP` y, durante el despliegue, para la IP del runner.

```bash
curl -s -o /dev/null -w '%{http_code}\n' <ApiUrl>/vehiculos
curl -s -o /dev/null -w '%{http_code}\n' http://<ManagerIpPublica>/vehiculos
curl -s -o /dev/null -w '%{http_code}\n' <ApiUrl>/usuarios
seq 1 200 | xargs -P 100 -I{} curl -s -o /dev/null -w '%{http_code}\n' <ApiUrl>/preguntas-frecuentes | sort | uniq -c
```

Respuestas esperadas: 200, 403, 401 y, en la ráfaga de 200 pedidos con 100 en paralelo, una parte con 429. AWS aplica el límite de forma distribuida: con unos pocos pedidos seguidos no alcanza a notarse.

## 8. Decisiones del clúster

| Decisión | Escalabilidad | Disponibilidad | Mantenibilidad |
|---|---|---|---|
| 1 manager + 2 workers; los servicios solo en workers | Se agregan workers con un script | La gestión no compite con los servicios | Roles claros por nodo |
| Servicios sin estado, 2 réplicas repartidas | `docker service scale` en caliente | Si cae un worker, quedan réplicas en el otro | — |
| Rolling update `start-first` + healthcheck + rollback | — | Despliegues sin caída | Una versión mala se revierte sola |
| Límites y reservas por servicio | Swarm reparte según las reservas | Un servicio no ahoga al nodo | — |
| Overlay; solo el edge publica un puerto | — | — | Un solo punto de entrada |
| Imágenes inmutables con tag = SHA | — | Rollback a una versión exacta | Se sabe qué commit corre |
| JWT validado en cada servicio | Sin llamadas extra a `auth` | Si `auth` cae, el resto sigue atendiendo | — |
| Cola + Lambda para la evaluación | La Lambda escala sola con la cola | Lo que falla se reintenta o queda en la DLQ | La regla vive en un solo lugar |

**Limitaciones conocidas y su solución en producción:**

| Limitación (por costo o por el lab) | En producción |
|---|---|
| Un solo manager | 3 managers |
| MySQL dentro del clúster | Amazon RDS |
| Cabecera secreta por HTTP entre el gateway y el clúster | VPC Link + balanceador privado, con TLS |
| Claves visibles con `docker service inspect` | Docker secrets o AWS Secrets Manager |
| `LabRole` con permisos amplios | Roles de mínimo privilegio |
