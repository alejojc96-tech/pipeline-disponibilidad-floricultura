# Pipeline de Disponibilidad, Variación Histórica y Costos *Landed* en Floricultura

## Resumen Ejecutivo

En la comercialización mayorista de flores, las fincas envían listados diarios de disponibilidad al correo en formatos variados, con diferencias de nomenclatura, tallos por caja y costos unitarios en origen. Sin un flujo estandarizado ni un historial estructurado, revisar cambios de precio entre días o calcular el costo real de un producto puesto en destino (considerando dimensiones de caja y flete) resulta lento y propenso a errores manuales.

Este proyecto construye un flujo de datos de extremo a extremo (*end-to-end*) que combina:
1. **Estandarización y cálculo operativo diario:** Conversión de disponibilidades de fincas a CSV estructurados con apoyo de Claude, centralización en SharePoint/OneDrive y procesamiento ágil en **Excel con Power Query** para apoyar decisiones comerciales inmediatas (cubicaje, fletes y márgenes).
2. **Almacenamiento histórico y analítica en SQL:** Carga controlada en **PostgreSQL (pgAdmin 4)** mediante un patrón *staging-to-fact*, normalización de datos, seguimiento de variaciones de precios entre fechas mediante funciones de ventana (`LAG`) y cruce dimensional con `dim_finca_caja` para análisis de costos aterrizados.

> **Nota sobre confidencialidad de datos:** Este repositorio documenta la arquitectura, las reglas de transformación y las consultas analíticas del flujo. Los ejemplos y capturas de referencia utilizan datos anonimizados o de prueba, sin exponer información comercial sensible, listas de precios reales ni datos de terceros.

---

## Arquitectura del Flujo de Datos

```text
                    [Listas diarias de fincas]
                                │
                                ▼
             [Lectura y estandarización a CSV (Claude)]
                                │
                                ▼
                       [SharePoint / OneDrive]
                                │
              ┌─────────────────┴─────────────────┐
              ▼                                   ▼
      [Excel + Power Query]               [PostgreSQL + pgAdmin 4]
   (Cubicaje, flete y márgenes)              (stg_disponibilidades)
                                                  │
                                                  ▼
                                       [Limpieza y normalización]
                                      (UPPER/TRIM, COALESCE/NULLIF)
                                                  │
                                                  ▼
                                        [hechos_disponibilidades]
                                         + [dim_finca_caja]
                                                  │
                                                  ▼
                                    [Variación de precios (LAG) y
                                     análisis de costos landed]
```                                    

## Fase 1: Operación Diaria (Claude, SharePoint y Excel Power Query)

1. **Estandarización de entrada:** Se transforman las disponibilidades entrantes a una estructura tabular consistente con campos clave como origen, finca, categoria, variedad, grado, tipo_caja, tallos_caja y costo_finca_tallo.

2. **Gestión de archivos:** Los archivos diarios se organizan en SharePoint/OneDrive manteniendo trazabilidad por fecha.

3. **Cálculo operativo (`01_disponibilidades_limpieza.pq`):** Excel con Power Query ingesta el CSV más reciente (o el de la fecha indicada en `tbl_Parametros`), cruza dimensiones desde `tbl_BoxDimensions` y calcula volumen en pies cúbicos, estimaciones de flete (ruta Miami–Nueva York), *landed cost* por tallo y precios de venta según `GPM_Objetivo`.

4. **Salida comercial (`02_price_list_salida.pq`/ `4_PriceList`):** Filtra registros con precio válido (`Precio_NY_Tallo > 0`), oculta campos internos de costos y márgenes (`costo_finca_tallo`, `Costo_Landed_Tallo`, `Ganancia_Caja_USD`) y renombra las columnas para generar la lista de precios lista para uso comercial.

## Fase 2: Historial y Analítica en PostgreSQL

1. **Tabla de staging (stg_disponibilidades):** Recibe los lotes CSV importados desde pgAdmin 4 (se alinean las columnas del archivo antes de cargar).

2. **Tabla de hechos (hechos_disponibilidades):** Almacena el historial limpio con fecha de disponibilidad (DATE), precisión decimal (NUMERIC(10, 4)) para montos y restricciones NOT NULL en campos críticos.

3. **Tabla dimensional (dim_finca_caja):** Maestro de parámetros volumétricos y de caja por finca, y tipo/código de caja para calcular dimensiones, flete y landed cost.

## Reglas de Calidad de Datos y Decisiones Clave

1. **Precisión numérica:** Se emplea NUMERIC(10, 4) en costos unitarios para evitar errores de redondeo de punto flotante en cálculos financieros.

2. **Normalización de texto:** Se aplican UPPER(TRIM(...)) al pasar de staging a hechos para unificar mayúsculas/minúsculas y eliminar espacios accidentales que romperían agrupaciones o JOINs.

3. **Tratamiento de valores vacíos o nulos:** Cuando tipo_caja llega vacío en algún registro del CSV, se estandariza con COALESCE(NULLIF(UPPER(TRIM(tipo_caja)), ''), 'SIN_CAJA') en lugar de dejar nulos que fallen contra NOT NULL o dificulten el análisis.

4. **Garantía de unicidad producto-día antes de `LAG()`:** En condiciones normales, cada combinación única de producto (`origen`, `finca`, `categoria`, `variedad`, `grado`, `tipo_caja`, `tallos_caja`) debe tener un único precio por fecha. Como medida preventiva frente a posibles duplicados o anomalías en los archivos de origen, se consolida previamente por producto y fecha para asegurar que `LAG()` compare exclusivamente lecturas entre días distintos.

5. **Protección contra división por cero:** En cálculos porcentuales se utiliza NULLIF(precio_anterior, 0).

## Estructura del Repositorio

- **README.md:** Visión general del proyecto, arquitectura del flujo, reglas de calidad y guía de navegación.

- **docs/excel_configuracion.md:** Contrato de entradas de configuración (`tbl_Parametros` y `tbl_BoxDimensions`) usadas por Power Query, sin valores sensibles.

- **power_query/01_disponibilidades_limpieza.pq:** Consulta en lenguaje M para ingesta de CSV diarios desde SharePoint, lectura de parámetros, cruce con dimensiones de caja (`tbl_BoxDimensions`) y cálculo de logística, *landed cost* y precios de venta (MIA / NY).

- **power_query/02_price_list_salida.pq:** Capa de salida comercial (`4_PriceList`) que filtra precios válidos, oculta costos/márgenes internos y renombra columnas.

- **sql/01_ddl_tablas.sql:** Definición de tablas (`stg_disponibilidades`, `hechos_disponibilidades`, `dim_finca_caja`).

- **sql/02_etl_staging_a_hechos.sql:** Carga desde staging, normalización (UPPER/TRIM) y tratamiento de nulos.

- **sql/03_variacion_precios_diaria.sql:** Consolidación por producto y día, y cálculo de variaciones históricas con LAG().

- **sql/04_landed_cost_y_margen.sql:** Cruce con `dim_finca_caja` (JOIN) para cubicaje, flete y landed cost.