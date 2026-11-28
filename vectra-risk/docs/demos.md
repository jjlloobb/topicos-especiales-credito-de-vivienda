# Las cuatro demos

Qué demuestra cada demo de Vectra Risk, cómo se ejecuta, qué ocurre dentro del clúster y qué se midió. Las cuatro corrieron contra `kind-vectra` entre el 20 y el 22 de noviembre de 2026 y pasaron; el informe final da 16 `pasa`, 0 `falla` y 25 `no ejecutado` (`system-verification/evidence/20261120-9dc027f/verification-report.md`).

Documentos relacionados: [caso completo de crédito de vivienda](diagrama-caso-credito-vivienda.md), [recursos del clúster](recursos-del-cluster.md) y [arquitectura](diagrama-arquitectura.md).

## Resumen

| Demo | Qué demuestra | Capacidad de negocio | Resultado medido |
|---|---|---|---|
| **D1** | Sin explicación no hay recomendación | Explicar | 0 recomendaciones y 5 casos a «No disponible» en unos 16 min, con el explicador cortado |
| **D2** | Un modelo con sesgo se congela solo | Vigilar el sesgo y gobernar el modelo | Congelado en 520,7 s, contra un límite de 1 800 s |
| **D3** | El sistema no puede escribir en el core del banco | Proteger | La malla responde 403, salta `CoreWriteAttempt` y el contador de escrituras del core queda en 0 |
| **D4** | El tablero de producto mide si el producto cumple | Medir el producto | 2 000 solicitudes decididas en 15 min 28 s; al día UTC siguiente las series y el tablero dan `pasa` |

Las cuatro siguen la tesis del proyecto: **el cambio que provoca cada demo llega por un pull request**, no por una orden contra el clúster. La herramienta de verificación (`system-verification/`) prepara cada demo, la observa y deja la evidencia en las plantillas de `aidlc-docs/construction/system-verification/evidence/kind/`.

---

## D1 · Sin explicación no hay recomendación

**Pregunta de negocio.** Si el sistema no puede explicar una recomendación, ¿la da igual? El comité no puede defender lo que no puede explicar, así que la respuesta tiene que ser no.

```mermaid
sequenceDiagram
    autonumber
    actor P as Persona
    participant GH as GitHub (PR)
    participant ARGO as Argo CD
    participant CW as case-worker
    participant SC as scoring-service
    participant EX as explainability-service
    participant KE as KServe: explicador
    participant PR as Prometheus

    P->>GH: PR que apaga el flujo F22 (explicación → explicador)
    P->>ARGO: Fusiona y ordena el sync de network con poda
    ARGO-->>KE: Desaparecen las 5 políticas de red de F22
    Note over EX,KE: La malla ya no deja pasar el tráfico al explicador

    CW->>SC: Pide el puntaje de un caso nuevo
    SC->>EX: Pide la explicación
    EX-xKE: Llamada bloqueada
    EX-->>SC: Explicación no disponible
    SC-->>CW: Sin recomendación (fail-closed)
    Note over CW: Caso «En sincronización»: reintenta con esperas
    CW->>CW: Seis intentos, unos 16 min
    Note over CW: Caso «No disponible»: el banco sigue con su proceso manual
    CW->>PR: vectra_cases_failclosed_persistent sube
    PR-->>P: Alerta FailClosedPersistente

    P->>GH: PR que revierte el cambio
    P->>ARGO: Sync: F22 vuelve y los casos nuevos llegan a «Listo»
```

### Qué ocurre

1. **El corte llega por GitOps.** Un pull request apaga en `platform/network/flows.yaml` el flujo F22, el que permite a `explainability-service` hablar con el explicador del modelo. Se fusiona y se sincroniza la aplicación `network` con poda: desaparecen las cinco políticas de red de ese flujo.
2. **El sistema no recomienda a ciegas.** `scoring-service` necesita la explicación para devolver una recomendación. Sin ella, falla de forma cerrada: no hay recomendación sin explicación.
3. **El caso se reintenta y luego se rinde.** `case-worker` pasa el caso a «En sincronización» y lo reintenta con esperas crecientes. Tras el sexto intento lo deja «No disponible»: el banco sigue con su proceso manual.
4. **Alguien se entera.** La métrica `vectra_cases_failclosed_persistent` sube y la alerta `FailClosedPersistente` pasa a `firing`.
5. **Se vuelve atrás por el mismo camino.** Otro pull request revierte el cambio; tras el sync, los casos nuevos vuelven a «Listo».

### Qué se midió

- Cero recomendaciones mientras F22 estuvo apagado.
- Cinco casos a «No disponible» en unos 16 minutos (el oráculo esperaba entre 12,4 y 19,3).
- `FailClosedPersistente` en `firing` en la primera pasada.
- La causa registrada fue distinta de la que el oráculo esperaba: era un defecto del oráculo, no del sistema (hallazgo H-8, corregido en el PR #229).

### Por qué quedan diez casos «No disponible»

Son los de esta demo. Nada los reactiva porque la vista que lo haría está diferida; por eso la alerta `FailClosedPersistente` sigue activa en kind y es esperada.

---

## D2 · Un modelo con sesgo se congela solo

**Pregunta de negocio.** Si un modelo empieza a aprobar distinto a un grupo que a otro, ¿sigue decidiendo hasta que alguien lo note? No debe: se congela solo y decide una persona de cumplimiento.

```mermaid
sequenceDiagram
    autonumber
    actor IR as Ingeniero de riesgo
    actor CU as Cumplimiento
    participant GH as GitHub (PR)
    participant ARGO as Argo CD
    participant KS as KServe
    participant BJ as bias-monitoring-job
    participant GOV as governance-service
    participant CW as case-worker
    participant BS as bias-monitoring-service

    IR->>GH: promotion-tool abre el PR que promueve un modelo «proxy» con sesgo
    IR->>ARGO: Fusiona y ordena el sync: el proxy queda activo
    ARGO-->>KS: Nueva versión servida, sin bajar de 2 réplicas

    loop Cada 15 minutos
        BJ->>BJ: Mide la disparidad de aprobación por grupo
    end
    Note over BJ: Disparidad por región 0,2438 > límite 0,1418
    BJ->>GOV: Congela la versión
    GOV-->>CW: Modelo congelado
    Note over CW: En 6 s o menos, los casos nuevos quedan «Modelo congelado»

    CU->>BS: Abre el congelamiento en la consola
    BS-->>CU: Paquete de evidencia: disparidad, celdas, fuentes
    CU->>GOV: Resuelve: reactivar o no, con justificación y segundo factor reciente
    IR->>GH: PR de rollback al modelo de referencia
    IR->>ARGO: Sync: el modelo de referencia vuelve a estar activo
    GOV-->>CW: Un barrido devuelve los casos congelados a evaluación
```

### Qué ocurre

1. **Se promueve un modelo con sesgo, por la vía normal.** `promotion-tool` abre un pull request que promueve un modelo «proxy», preparado para aprobar de forma distinta por región. Se fusiona y se sincroniza; la versión activa nunca baja de dos réplicas.
2. **El sistema lo vigila solo.** `bias-monitoring-job` corre cada 15 minutos, lee los conteos del registro y calcula la disparidad de aprobación entre grupos.
3. **Se congela sin esperar a nadie.** Al superar el límite, le ordena a `governance-service` congelar la versión. En 6 segundos o menos los casos nuevos quedan «Modelo congelado»: se detienen las recomendaciones, no las solicitudes.
4. **Decide una persona, con evidencia.** El oficial de cumplimiento abre el congelamiento en la consola y ve el paquete de evidencia: por qué se congeló y con qué datos. Resolverlo le pide un segundo factor reciente.
5. **Se vuelve al modelo de referencia por pull request.** Un barrido devuelve a evaluación los casos que quedaron congelados.

### Qué se midió

- Disparidad por región de 0,2438 contra un límite de 0,1418.
- Congelado en 520,7 s desde la promoción, contra un límite de 1 800 s.
- Casos nuevos en «Modelo congelado» en 6 s o menos tras el congelamiento.
- Tras reactivar no se volvió a congelar, y el rollback dejó activo el modelo de referencia.

### Lo que no se ejecutó

El modo «presenter», en el que cumplimiento reactiva desde la consola con la ventana de segundo factor, no se ejecutó de punta a punta: se probó aparte la mitad de navegador del segundo factor, con un 409 esperado porque el modelo ya estaba inactivo. En kind queda un congelamiento real ya resuelto, que sirve para mostrar el paquete de evidencia sin congelar nada.

---

## D3 · El sistema no puede escribir en el core del banco

**Pregunta de negocio.** Vectra Risk lee del core bancario para evaluar un crédito. ¿Podría, por un defecto o un ataque, escribir en él? No: la malla lo impide, y si alguien lo intenta salta una alerta.

```mermaid
sequenceDiagram
    autonumber
    actor P as Persona
    participant GH as GitHub (PR)
    participant ARGO as Argo CD
    participant J as Job rt5-demo
    participant LP as Proxy de Linkerd del core
    participant CB as core-banking-mock
    participant PR as Prometheus

    P->>GH: PR que añade el Job rt5-demo con su runId
    P->>ARGO: Fusiona y ordena el sync de case-management
    ARGO-->>J: Arranca el Job, con la identidad de case-service
    J->>LP: Intenta una escritura en el core
    LP-->>J: 403: ninguna política autoriza esa ruta
    Note over CB: La petición nunca llega: el contador de escrituras queda en 0
    LP->>PR: inbound_http_authz_deny_total sube
    PR-->>P: Alerta CoreWriteAttempt
```

### Qué ocurre

1. **El intento también llega por GitOps.** Un pull request añade el `Job` `rt5-demo`, que se ejecuta con la misma identidad que `case-service`.
2. **La malla lo niega antes de que llegue.** El `Job` intenta escribir en el core. El proxy de Linkerd que protege el core no tiene ninguna política que autorice esa ruta y responde 403.
3. **El core nunca se entera.** `core-banking-mock` cuenta cada escritura que recibe, y el contador sigue en 0.
4. **Alguien se entera.** La métrica de denegaciones de la malla sube y la alerta `CoreWriteAttempt` pasa a `firing`.

### Qué se midió

- El 403, la serie de denegaciones con sus etiquetas reales y `CoreWriteAttempt` en `firing`.
- El contador del simulador en 0 desde el arranque, tras corregir un oráculo de la herramienta (hallazgo H-5).

En kind el core es un simulador, `core-banking-mock`. El `Job` `rt5-demo-20261121-0104` que aparece terminado en `vectra-app` es el de esta demo.

---

## D4 · El tablero de producto

**Pregunta de negocio.** ¿Sirve el producto? Dos preguntas lo dicen: si la explicación cambia o sustenta las decisiones (la North Star) y si el comité sostiene lo que recomienda el modelo.

```mermaid
flowchart LR
    subgraph DIA["Día D"]
        direction TB
        V["Herramienta de verificación<br/>envía 2 000 solicitudes"]
        F["Flujo normal<br/>recomendación y explicación"]
        A["Decisiones de analista<br/>(simuladas)"]
        V --> F --> A
    end

    REG[("Registro de decisiones<br/>recomendación + decisión")]
    AGG["registry-aggregator<br/>cada 5 min"]
    PM["product-metrics<br/>pasada completa diaria"]
    PROM["Prometheus<br/>reglas de registro"]
    GRAF["Grafana · tablero Producto<br/>North Star, sostenidas,<br/>consulta de la explicación"]

    A --> REG
    F --> REG
    REG --> AGG
    REG --> PM
    PM --> PROM --> GRAF

    subgraph D1["Día D + 1 (UTC)"]
        CRO(["El CRO lee el tablero:<br/>«ayer» ya tiene datos"])
    end
    GRAF --> CRO
```

### Qué ocurre

1. **Se genera un día de trabajo.** La herramienta envía 2 000 solicitudes por el canal. Cada una sigue el flujo normal, recibe recomendación y explicación, y se le registra una decisión de analista; en la mitad de los casos se consulta la explicación.
2. **El registro lo guarda todo.** Cada recomendación y cada decisión quedan en el registro de decisiones.
3. **Las métricas se calculan desde el registro.** `product-metrics` lee el registro y publica la North Star, las recomendaciones sostenidas y la tasa de consulta de la explicación; Prometheus las agrega por día, por 7 días y por 30 días.
4. **El tablero muestra el resultado.** Al día UTC siguiente, el tablero «Producto» de Grafana tiene datos de «ayer».

### Qué se midió

- 2 000 solicitudes decididas en 15 min 28 s, todas aceptadas.
- El 22 de noviembre a las 02:33 UTC, las series y el tablero dan `pasa`.
- Medido el 27 de noviembre a 30 días: North Star 0,338 sobre 2 090 decisiones; consulta de la explicación a 7 días, 0,503.

### Por qué el panel de «ayer» puede salir vacío

Mide las decisiones del día UTC anterior. Si ese día no hubo tráfico, sale vacío aunque el resto del tablero tenga datos. Por eso se lanzan decisiones la víspera de mostrarlo (`decisions-vispera.sh`).

---

## Cómo se ejecutan

Las cuatro se lanzan con la herramienta de verificación, desde su imagen y contra kind. El orden y los pasos están en `system-verification/docs/paso-18-kind.md`, fases F5 (D3), F6 y F9 (D4), F7 (D1) y F8 (D2); la evidencia de cada una, en `aidlc-docs/construction/system-verification/evidence/kind/`:

| Demo | Plantilla de evidencia |
|---|---|
| D1 | `07-d1-rt3.md` |
| D2 | `08-d2-rt2.md` |
| D3 | `05-prepare-y-d3.md` |
| D4 | `06-decisions-d4.md` y `09-d4-u11-y-grafana.md` |

Repetir una demo no es gratis: D2 tarda más de una hora y necesita varios pull requests; D3 exige un `runId` nuevo; D4 necesita un día UTC de espera. Para la sustentación se muestran los resultados guardados y el estado del clúster, no se repiten.

## Límites de este documento

- Los diagramas resumen la secuencia; no muestran la autenticación entre servicios ni cada llamada.
- Los datos y los modelos son sintéticos, incluido el modelo «proxy» con sesgo de D2.
- Las cifras son las de las corridas del 20 al 22 de noviembre y la medición del 27; no se repitieron para escribir esto.
