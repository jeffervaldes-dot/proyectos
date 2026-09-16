# Reconstrucción de Prompts: Dataflow Gen2 — Consolidación Multi-sitio PEIs

Documento que rastrea la cadena de prompts inferida que generó el artefacto publicado en:  
https://claude.ai/code/artifact/a82ccd01-8513-402b-91f2-553893ab6ef9

---

## Contexto General

El artefacto es una **guía verificada contra Microsoft Learn** (abril–agosto 2026) para consolidar una tabla de Excel `TablaPEI` repartida en **7 sitios de SharePoint** (+10.000 archivos) usando **Dataflow Gen2** en Microsoft Fabric. La restricción clave: sin permisos para crear Service Principal en Entra ID, solo autenticación con usuario propio.

El documento muestra iteraciones basadas en:
- Diseño inicial (base)
- Revelación de escala real (7 sitios, +10.000 archivos)
- Auditoría de requisitos (archivos nuevos/modificados/corruptos)
- Validación de soluciones (Incremental Refresh nativo vs. manual)
- Decisiones arquitectónicas (1 Dataflow por sitio vs. 7 queries en uno)
- Bugs descubiertos en construcción en vivo (errores Excel silenciosos, columnas `Any` descartadas)
- Cierre operativo (backfill, operación diaria, orquestación, checklist)

---

## Secuencia Reconstruida: 8 Prompts

### Prompt 0 — Diseño Base (Contexto Previo)

**Usuario preguntó:**
> "Necesito diseñar en Microsoft Fabric un Dataflow Gen2 que consolide una tabla de Excel llamada `TablaPEI` que vive en varios sitios de SharePoint. No puedo usar Notebooks (Spark) para la ingesta porque no tengo permisos para crear un Service Principal/App Registration en Entra ID — necesito autenticar con mi propio usuario. Dame la función M para extraer la tabla de cada archivo con manejo de errores por archivo (try/otherwise) y el diseño para escribir a un Lakehouse con columnas de trazabilidad."

**Respuesta generó:**
- Función `fnExtraerTablaPEI(Contenido as binary, NombreTabla as text)` con `try/otherwise` por archivo
- Columnas de trazabilidad: `SitioOrigen`, `BibliotecaOrigen`, `CarpetaOrigen`, `ArchivoOrigen`, `RutaOrigen`, `Fecha_Modificado`
- Destino Lakehouse con **Append**
- Diseño inicial con una única query por sitio o consolidada

---

### Prompt 1 — Revelar Escala Real

**Usuario reveló:**
> "Esto va a operar a una escala mucho mayor: 7 sitios de SharePoint, bibliotecas organizadas en carpetas Año/Mes, +10.000 archivos Excel en total, misma tabla en todos. Sigo sin poder usar Notebooks para la ingesta, autenticación con mi usuario. Verifica todo contra Microsoft Learn actualizado y rediseña la arquitectura para esta escala — 'releer todo el sitio en cada refresh' no va a aguantar."

**Respuesta generó (Secciones 1, 2, 6, 12–14):**
- Validación: `SharePoint.Files`/`SharePoint.Contents` no soportan query folding
- Diagrama Mermaid de arquitectura con 7 Dataflows paralelos + Pipeline + Notebook
- Parámetros: `AñoProceso`, `LimitarPorAño`, `NombreSitio`, `UrlSitio`, `NombreTablaPEI`
- Operación incremental: solo procesar archivos nuevos/modificados, no releer todo el sitio
- Query de metadatos (lista solo, sin descargar binarios) filtrada por año si aplica
- Staging habilitado en queries no-foldables
- Modern Evaluator como optimización documentada
- Limitaciones confirmadas específicas de esta escala

---

### Prompt 2 — Auditoría de Requisitos

**Usuario pidió:**
> "¿El diseño contempla correctamente los archivos nuevos, los modificados, y los corruptos o que no son Excel? Revísalo con cuidado, no des por sentado que ya funciona."

**Respuesta generó (Sección 0 — Tabla de Huecos):**
- **Archivos nuevos**: ✅ Ya funcionaba
- **Archivos modificados**: ❌ Fue un hueco real — el watermark global original fallaba si un archivo viejo se editaba después de que el máximo global avanzara
  - **Corrección aplicada**: Comparación **por archivo** (cada archivo contra su propia última fecha cargada), no máximo de sitio
- **Que la edición reemplace, no duplique**: ❌ `Append` puro dejaba ambas versiones
  - **Corrección aplicada**: Lógica en Notebook: "última versión gana por archivo" (Bronze histórico, Gold solo vigente)
- **Archivos corruptos**: ✅ Ya funcionaba con `try/otherwise` en `fnExtraerTablaPEI`
- **Archivos no-Excel**: ❌ Se descartaban en silencio sin quedar registrados
  - **Corrección aplicada**: Clasificación explícita en `PEI_Errores_Carga` con motivo

---

### Prompt 3 — Investigar Solución Nativa

**Usuario cuestionó:**
> "¿Por qué no usamos el Incremental Refresh nativo de Dataflow Gen2 en vez de un patrón manual? Investiga en la documentación oficial si aplica a un conector de SharePoint antes de descartarlo."

**Respuesta generó (Sección 3):**
- **Documentación citada:**
  - [Incremental refresh in Dataflow Gen2](https://learn.microsoft.com/en-us/fabric/data-factory/dataflow-gen2-incremental-refresh)
  - [Pattern to incrementally amass data with Dataflow Gen2](https://learn.microsoft.com/en-us/fabric/data-factory/tutorial-setup-incremental-refresh-with-dataflows-gen2)
- **Hallazgo:** Incremental Refresh nativo requiere "data source that supports folding"; `SharePoint.Files`/`SharePoint.Contents` **no soportan folding** (REST-based, no SQL-based)
- **Validación:** Si activas Incremental Refresh nativo sobre SharePoint, la validación de "fully fold" **falla al publicar**
- **Solución:** Patrón manual recomendado por Microsoft exactamente para este caso (fuentes sin folding): leer máximo ya cargado, filtrar origen para traer solo posterior, `Append`

---

### Prompt 4 — Decidir Arquitectura (1 vs. 7 Dataflows)

**Usuario cuestionó:**
> "Antes agrupábamos los sitios como queries de un mismo Dataflow. ¿Sigue siendo lo mejor a este volumen, o conviene separarlos? Justifica con implicaciones reales de rendimiento y mantenimiento."

**Respuesta generó (Sección 4 — Tabla Razón/Detalle):**
- **Paralelismo real**: 7 items de Dataflow separados pueden ejecutarse en paralelo; dentro de uno solo, las queries compiten por contexto de evaluación
- **Aislamiento de fallas**: Si Sitio 4 falla, no bloquea publicación/refresh de Sitios 1–3 y 5–7
- **Diagnóstico**: Historial de refresh por item — ves de inmediato cuál sitio falló y cuánto tardó cada uno
- **Costo real**: Duplicar funciones en 7 items (no hay librería de funciones compartida entre items de Dataflow Gen2)
- **Mitigación**: Construir y validar en 1 sitio primero, después duplicar de forma controlada

---

### Prompt 5 — Reporte de Bug #1: Errores Excel Silenciosos

**Usuario reportó de construcción en vivo:**
> "Ya lo construí en Fabric y probé con archivos reales. Hay celdas con errores nativos de Excel (#N/A, #REF!) y fechas mal escritas que no truenan en el try/otherwise — el error solo aparece al escribir al Lakehouse, fuera del alcance del try. Probé con `Table.Buffer` pensando que forzaría la evaluación, pero el error persiste idéntico. ¿Por qué, y cómo lo soluciono sin perder el aislamiento por archivo?"

**Respuesta generó (Sección 5 — Función Corregida + Explicación):**
- **Raíz:** Power Query evalúa columnas de forma perezosa (lazy evaluation). El tipo de una columna se "promete" en `Table.TransformColumnTypes`, pero el error real **no se dispara hasta que algo más adelante intenta leer esa celda** — momento en que está fuera del alcance del `try` que envuelve la función
- **Por qué `Table.Buffer` no funciona:** Estabiliza/cachea resultados para evitar reevaluaciones, pero **no garantiza que un error oculto en una celda se lance como excepción capturable** — es un malentendido común
- **Solución:** Revisar explícitamente cada valor de columnas críticas (fecha, número) contando fallos con `try` **a nivel de valor individual** — porque el resultado es un número simple (no una celda), Power Query está obligado a evaluarlo de inmediato, y si hay inválido, el `error` se lanza dentro del `let`, donde el `try` sí lo atrapa
- **Función resultante:** Versión con validación explícita de:
  - Errores nativos de Excel (#N/A, #REF!, #VALUE!, etc.) en cualquier columna
  - Fechas inválidas en columnas de fecha especificadas
  - Números inválidos en columnas numéricas especificadas

---

### Prompt 6 — Reporte de Bug #2: Columnas `Any` Descartadas Silenciosamente

**Usuario reportó de construcción en vivo:**
> "Cuando expando `TablaExtraida`, la vista previa se ve perfecta con todas las columnas, pero en el Lakehouse me faltan columnas sin ningún error que lo explique. ¿Qué pasa?"

**Respuesta generó (Blockquote "Trampa confirmada..." en Sección 6.3):**
- **Raíz:** Al expandir `TablaExtraida` (ícono ⤢), las columnas que salen del Excel quedan con tipo `Any` por defecto
- **Problema:** El destino Lakehouse **no sabe mapear `Any` a una columna Delta** y **las excluye en silencio** — la consulta se ve perfecta en la vista previa (todas las columnas, con datos), pero la tabla física en el Lakehouse termina solo con columnas que ya tenían tipo explícito (trazabilidad/metadatos), sin ningún error visible
- **Solución:** Después de expandir `TablaExtraida`, **forzar detección de tipo** en todas las columnas nuevas (clic derecho en encabezado → Cambiar tipo, o **Transformar → Detectar tipo de datos**) **antes de configurar el destino**
- **Replicabilidad:** Este paso debe replicarse en los 7 sitios — es fácil de olvidar porque no genera error de validación, solo datos faltantes silenciosos

---

### Prompt 7 — Cierre Operativo: Guía Completa Final

**Usuario pidió:**
> "Dame la guía completa y final: carga histórica sin saturar capacidad, paso a operación diaria, réplica a los 7 sitios, orquestación con Pipeline + Notebook para el ETL Bronze→Gold, ajustes de rendimiento verificados, consumo en Power BI, y un checklist de arranque. Incluye un diagrama de la arquitectura."

**Respuesta generó (Secciones 7–11, 15 + Diagrama Mermaid Sección 2):**
- **Sección 7 — Backfill histórico:**
  - Controlado por año (`AñoProceso` parámetro, `LimitarPorAño = TRUE`)
  - Rango 2022–actual, una corrida manual por año
  - Verificación de `PEI_Errores_Carga` después de cada año
  - Evita timeout/consumo CU descontrolado en una sola corrida gigante
- **Sección 8 — Operación normal:**
  - `LimitarPorAño = FALSE` (desactivar filtro de año a propósito)
  - Refresh diario programado
  - Listar metadatos de todo el sitio (barato), procesar solo lo nuevo/modificado
  - Detecta ediciones a archivos viejos porque no hay límite de año
- **Sección 9 — Replicación:**
  - Duplicar `DF_PEI_Site1` a Sitios 2–7
  - Cambiar `UrlSitio`, `NombreSitio` en parámetros
  - Resetear `AñoProceso = 2022` y `LimitarPorAño = TRUE` para backfill de cada sitio
- **Sección 10 — Pipeline (Orquestación):**
  - 7 actividades Dataflow (paralelo o lotes controlados)
  - 1 actividad Notebook al final (On Success de todas las 7)
  - Scheduler único por pipeline (reemplaza schedules individuales)
- **Sección 11 — ETL Bronze→Gold (Notebook PySpark):**
  - Deduplicación (`dropDuplicates()`)
  - "Última versión gana": `groupBy(RutaOrigen)`, max de fecha, join para filtrar vigentes
  - Limpieza / reglas de negocio específicas del PEI
  - `mode("overwrite")` intencionalmente (Gold se recalcula completa cada corrida, es seguro porque ya está leyendo desde Lakehouse, rápido)
- **Sección 12 — Ajustes de Rendimiento:**
  - ✅ Staging habilitado en queries no-foldables
  - ✅ Modern Query Evaluation Engine (si disponible en tenant)
  - ❌ Fast Copy (no aplica — Excel.Workbook nunca folda)
  - ✅ Filtro de diseño aparte (para que editor no intente cargar miles de filas en vista previa)
  - ✅ Optimized Copy to Lakehouse (Preview)
  - ✅ Monitoreo de Capacity Units durante backfill
- **Sección 13 — Power BI:**
  - Lakehouse Gold → Direct Lake
  - Modelo semántico por defecto de Fabric
- **Sección 14 — Limitaciones Confirmadas:**
  - `SharePoint.Files` no soporta folding → Incremental Refresh nativo no es utilizable
  - Fast Copy no se activa para extracción de Excel
  - No hay librería de funciones compartida entre items Dataflow Gen2
  - Notebooks no autentican como usuario contra SharePoint sin Service Principal
  - Modern Evaluator requiere variante Dataflow Gen2 (CI/CD), no garantizado en todos los tenants
- **Sección 15 — Checklist de Arranque (15 pasos):**
  1. Construir y validar `DF_PEI_Site1` contra 1 mes de 1 sitio
  2. Correr backfill año por año (sección 7)
  3. Revisar `PEI_Errores_Carga` después de cada año
  4. Confirmar segundo refresh del mismo año **no duplica** filas
  5. Prueba explícita: editar archivo viejo, refresh con `LimitarPorAño = FALSE`, confirmar:
     - Fila nueva en `PEI_Consolidado` con `Fecha_Modificado` nueva
     - `PEI_Gold` solo muestra versión nueva (Notebook funcionó)
  6. Prueba archivo no-Excel: debe aparecer en `PEI_Errores_Carga` sin tumbar refresh
  7. Duplicar a Sitios 2–7 (sección 9)
  8. Correr backfill de cada sitio
  9. Armar Pipeline (sección 10)
  10. Armar Notebook (sección 11)
  11. Probar Pipeline+Notebook con datos de 1–2 sitios antes de programarlo con 7
  12. Programar Pipeline completo con `LimitarPorAño = FALSE` en todos
  13. Monitorear Capacity Units primera semana
  14. (Implícito) Transición a consumo en Power BI con Direct Lake
  15. (Mantenimiento) Monitorear `PEI_Errores_Carga` regularmente

---

## Patrones Iterativos Observados

1. **Validación contra documentación oficial** (Microsoft Learn)
2. **Revelación progresiva de escala** → rediseño de lo simple a lo resiliente
3. **Auditoría exhaustiva de requisitos** → captura de huecos reales
4. **Investigación de soluciones "obvias" nativas** → confirmación de por qué no aplican
5. **Decisiones de arquitectura justificadas** → trade-offs explícitos rendimiento vs. mantenibilidad
6. **Bugs descubiertos en construcción real** → no solo teoría, sino validación en Fabric
7. **Soluciones sin rodeos** → atacar la raíz (lazy evaluation), no síntomas (Table.Buffer)
8. **Checklist operativo de arranque** → cierre con pasos verificables, no solo guía teórica

---

## Alternativa: Prompt Único "De Una Vez"

Si no quieres repetir el ida y vuelta de las pruebas en vivo, este prompt único absorbe todos los hallazgos como requisitos ya conocidos:

```
Diseña y verifica contra Microsoft Learn actualizado una arquitectura en Microsoft Fabric 
con Dataflow Gen2 para consolidar una tabla `TablaPEI` repartida en 7 sitios de SharePoint 
(bibliotecas con carpetas Año/Mes, +10.000 archivos .xlsx). 

Restricciones: 
(1) Sin Notebook/Spark para la ingesta — sin permisos para Service Principal, autenticación 
    con mi usuario
(2) Distinguir nuevos, modificados (comparando fecha de modificación POR ARCHIVO, no 
    watermark global de sitio) y corruptos/no-Excel (clasificados explícitamente, no 
    descartados en silencio)
(3) Un archivo corrupto no debe tumbar el refresh, y los errores nativos de Excel o fechas 
    inválidas deben lanzar un error capturable ANTES del destino — Table.Buffer no sirve, 
    hay que validar valor por valor
(4) Forzar detección de tipo tras expandir columnas de Excel, porque Fabric descarta en 
    silencio columnas `Any` al escribir al Lakehouse
(5) Evalúa si el Incremental Refresh nativo aplica al conector de SharePoint antes de usar 
    un patrón manual
(6) Evalúa un Dataflow por sitio vs. uno solo con 7 queries

Entrega: 
- Arquitectura con diagrama
- Función M de extracción
- Parámetros
- Queries de detección
- Destino Lakehouse
- Backfill y operación diaria
- Réplica a 7 sitios
- Orquestación Pipeline+Notebook para Bronze→Gold
- Consumo en Power BI
- Ajustes de rendimiento
- Limitaciones confirmadas
- Checklist de arranque
```

---

## Notas

- Este documento es una **reconstrucción inferida** a partir del artefacto original (no tenemos la conversación original)
- La secuencia de 8 prompts refleja el flujo lógico de desarrollo observado en el artefacto final
- Cada prompt generó hallazgos específicos documentados en el artefacto
- Las "pruebas en vivo" (Prompts 5–6) son críticas — demuestran que la guía no es teórica, fue validada contra Fabric real
