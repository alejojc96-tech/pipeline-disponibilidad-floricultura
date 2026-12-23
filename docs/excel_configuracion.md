# Configuración de Tablas de Entrada en Excel (`tbl_Parametros` y `tbl_BoxDimensions`)

Este documento describe el esquema, los tipos de datos y las reglas de uso de las tablas de configuración que alimentan la consulta `power_query/01_disponibilidades_limpieza.pq`. Por motivos de confidencialidad, no se incluyen valores operativos vigentes (tarifas de flete, márgenes ni listas de dimensiones reales).

---

## 1. Tabla `tbl_Parametros` (Pestaña 1)

Tabla en formato clave-valor con dos columnas esperadas: `Parametro` (texto) y `Valor` (fecha o número según corresponda).

- **`Fecha_Consulta`**
  - **Tipo esperado:** Fecha (`YYYY-MM-DD`) o vacío.
  - **Obligatorio:** No.
  - **Comportamiento:** Filtra el archivo CSV cuyo nombre contenga esa fecha. Si está vacía o no existe la fila, selecciona automáticamente el CSV más reciente en la carpeta de origen.

- **`GPM_Objetivo`**
  - **Tipo esperado:** Decimal (ejemplo: `0.25` = 25%).
  - **Obligatorio:** Sí.
  - **Comportamiento:** Margen bruto objetivo aplicado en la fórmula de venta: `Precio = Costo / (1 - GPM_Objetivo)`.

- **`Flete_MIA_NY_Kg`**
  - **Tipo esperado:** Decimal (USD).
  - **Obligatorio:** Sí.
  - **Comportamiento:** Tarifa logística aplicada al cálculo de flete MIA → NY sobre el volumen de la caja (`Cubos_Caja * Flete_MIA_NY_Kg`).

- **`Handling_Destino_Caja`**
  - **Tipo esperado:** Decimal (USD).
  - **Obligatorio:** Sí.
  - **Comportamiento:** Costo fijo de manejo por caja sumado al flete en envíos cuyo `origen` contiene `MIA`.

- **`Peso_Default_Kg`**
  - **Tipo esperado:** Decimal.
  - **Obligatorio:** Sí.
  - **Comportamiento:** Valor de respaldo asignado a `Cubos_Caja` cuando una combinación `finca` + `tipo_caja` no encuentra coincidencia en `tbl_BoxDimensions` o tiene dimensiones incompletas.

> **Nota técnica:** El script `01_disponibilidades_limpieza.pq` lee los valores de `tbl_Parametros` usando `Excel.CurrentWorkbook()`, por lo que requiere ejecutarse dentro de Microsoft Excel.

---

## 2. Tabla `tbl_BoxDimensions` (Pestaña 2)

Maestro de dimensiones volumétricas por finca y tipo/código de caja. Es el equivalente operativo en Excel de la futura tabla dimensional `dim_finca_caja` en PostgreSQL.

- **`FINCA`**
  - **Tipo esperado:** Texto.
  - **Normalización:** `UPPER(TRIM(...))`.
  - **Uso:** Parte de la clave compuesta de cruce (`LeftOuter`) contra `finca` del CSV.

- **`CODIGO DE CAJA`**
  - **Tipo esperado:** Texto.
  - **Normalización:** `UPPER(TRIM(...))`.
  - **Uso:** Parte de la clave compuesta de cruce (`LeftOuter`) contra `tipo_caja` del CSV.

- **`Largo Cms`**, **`Ancho Cms`**, **`Alto Cms`**
  - **Tipo esperado:** Decimal (`> 0`).
  - **Normalización:** `Number.From(...)`.
  - **Uso:** Dimensiones de la caja en centímetros para el cálculo de volumen.

### Regla de cálculo de volumen y respaldo

1. Si `Largo Cms`, `Ancho Cms` y `Alto Cms` están presentes (no nulos), el cubicaje en pies cúbicos se calcula como:
   `Cubos_Caja = (Largo_Cm * Ancho_Cm * Alto_Cm) / 28316.8466`
2. Si no existe coincidencia en `tbl_BoxDimensions` o falta alguna dimensión, se aplica el valor de respaldo `Peso_Default_Kg` para no interrumpir la corrida diaria.