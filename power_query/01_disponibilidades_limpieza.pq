/* ============================================================================
   Proyecto: Pipeline de Disponibilidad, Variación Histórica y Costos Landed
   Archivo:  power_query/01_disponibilidades_limpieza.pq
   Propósito: Ingestar CSV diarios de disponibilidad desde SharePoint, aplicar
              parámetros operativos (fecha y márgenes), cruzar dimensiones de
              caja y calcular costos landed y precios de venta (MIA / NY).

   Entradas esperadas:
     - SharePoint: carpeta con archivos CSV estandarizados (9 columnas, UTF-8).
     - tbl_Parametros: Fecha_Consulta (opcional), GPM_Objetivo,
       Flete_MIA_NY_Kg, Handling_Destino_Caja, Peso_Default_Kg.
     - tbl_BoxDimensions: FINCA, CODIGO DE CAJA, Largo Cms, Ancho Cms, Alto Cms.

   Supuestos y notas de portafolio:
     - Reemplazar <SHAREPOINT_SITE_URL> por la URL del sitio operativo
       (para no exponer URLs internas en repositorios públicos).
     - El cruce con tbl_BoxDimensions usa LeftOuter para conservar filas sin
       dimensiones registradas y aplicar un valor de respaldo.
     - Los precios de venta se calculan con margen bruto objetivo:
       Precio = Costo / (1 - GPM_Objetivo).
   ============================================================================ */

let
    // Reemplazar por la URL del sitio de SharePoint en el entorno de trabajo
    Origen = SharePoint.Files("<SHAREPOINT_SITE_URL>", [ApiVersion = 15]),

    // 0. Leer fecha opcional desde tbl_Parametros (si está vacía, toma el CSV más reciente)
    ParamRaw_Fecha = Excel.CurrentWorkbook(){[Name="tbl_Parametros"]}[Content],
    FilasFecha = Table.SelectRows(ParamRaw_Fecha, each Text.Trim(Text.From([Parametro])) = "Fecha_Consulta"),
    ValorFechaRaw = if Table.RowCount(FilasFecha) > 0 then FilasFecha{0}[Valor] else null,
    TextoFecha =
        if ValorFechaRaw = null or Text.Trim(Text.From(ValorFechaRaw)) = "" then
            null
        else if Value.Is(ValorFechaRaw, type date) or Value.Is(ValorFechaRaw, type datetime) or Value.Is(ValorFechaRaw, type datetimezone) then
            Date.ToText(DateTime.Date(DateTime.From(ValorFechaRaw)), "yyyy-MM-dd")
        else
            try Date.ToText(Date.From(Text.Trim(Text.From(ValorFechaRaw)), "es-CO"), "yyyy-MM-dd")
            otherwise Text.Trim(Text.From(ValorFechaRaw)),

    // Filtrar CSV dentro de la carpeta de disponibilidades estandarizadas
    #"Filas filtradas" = Table.SelectRows(Origen, each Text.Contains(Text.Lower([Folder Path]), "disponibilidades_claude") and Text.Lower([Extension]) = ".csv"),
    ArchivosDia = if TextoFecha = null then #"Filas filtradas" else Table.SelectRows(#"Filas filtradas", each Text.Contains(Text.Lower([Name]), Text.Lower(TextoFecha))),
    #"Filas ordenadas" = Table.Sort(ArchivosDia, {{"Name", Order.Descending}}),
    #"Conservar filas superiores" = Table.FirstN(#"Filas ordenadas", 1),

    // 1. Abrir dinámicamente el CSV seleccionado
    ArchivoReciente = #"Conservar filas superiores"{0}[Content],
    #"CSV importado" = Csv.Document(ArchivoReciente, [Delimiter=",", Columns=9, Encoding=65001, QuoteStyle=QuoteStyle.None]),
    #"Encabezados promovidos" = Table.PromoteHeaders(#"CSV importado", [PromoteAllScalars=true]),

    // 2. Tipado de datos (configuración regional en-US para decimales en costo_finca_tallo)
    #"Tipo cambiado con configuracion regional" = Table.TransformColumnTypes(#"Encabezados promovidos", {{"costo_finca_tallo", type number}}, "en-US"),
    TiposRestantes = Table.TransformColumnTypes(#"Tipo cambiado con configuracion regional", {
        {"origen", type text}, {"finca", type text}, {"categoria", type text},
        {"variedad", type text}, {"grado", type text}, {"tipo_caja", type text},
        {"tallos_caja", Int64.Type}, {"es_promocion", type text}
    }),

    // 3. Normalizar claves de cruce y completar indicador de promoción
    Mayusculas = Table.TransformColumns(TiposRestantes, {
        {"origen", each Text.Trim(Text.Upper(_)), type text},
        {"finca", each Text.Trim(Text.Upper(_)), type text},
        {"tipo_caja", each Text.Trim(Text.Upper(_)), type text},
        {"es_promocion", each if _ = null or Text.Trim(Text.From(_)) = "" then "NO" else Text.Trim(Text.Upper(Text.From(_))), type text}
    }),

    // 4. Leer parámetros financieros y logísticos desde tbl_Parametros
    ParamRaw = Excel.CurrentWorkbook(){[Name="tbl_Parametros"]}[Content],
    GPM = Number.From(Table.SelectRows(ParamRaw, each [Parametro] = "GPM_Objetivo"){0}[Valor]),
    FleteKg = Number.From(Table.SelectRows(ParamRaw, each [Parametro] = "Flete_MIA_NY_Kg"){0}[Valor]),
    HandlingCaja = Number.From(Table.SelectRows(ParamRaw, each [Parametro] = "Handling_Destino_Caja"){0}[Valor]),
    PesoDefault = Number.From(Table.SelectRows(ParamRaw, each [Parametro] = "Peso_Default_Kg"){0}[Valor]),

    // 5. Cruzar con dimensiones de caja y convertir cm³ a pies cúbicos (ft³)
    BoxDimRaw = Excel.CurrentWorkbook(){[Name="tbl_BoxDimensions"]}[Content],
    BoxDim = Table.TransformColumns(BoxDimRaw, {
        {"FINCA", each Text.Trim(Text.Upper(Text.From(_))), type text},
        {"CODIGO DE CAJA", each Text.Trim(Text.Upper(Text.From(_))), type text},
        {"Largo Cms", each Number.From(_), type number},
        {"Ancho Cms", each Number.From(_), type number},
        {"Alto Cms", each Number.From(_), type number}
    }),
    CruceBox = Table.NestedJoin(Mayusculas, {"finca", "tipo_caja"}, BoxDim, {"FINCA", "CODIGO DE CAJA"}, "Dim", JoinKind.LeftOuter),
    ExpandirDims = Table.ExpandTableColumn(CruceBox, "Dim", {"Largo Cms", "Ancho Cms", "Alto Cms"}, {"Largo_Cm", "Ancho_Cm", "Alto_Cm"}),
    AddCubos = Table.AddColumn(ExpandirDims, "Cubos_Caja", each
        if [Largo_Cm] <> null and [Ancho_Cm] <> null and [Alto_Cm] <> null
        then ([Largo_Cm] * [Ancho_Cm] * [Alto_Cm]) / 28316.8466
        else PesoDefault, type number),

    // 6. Calcular logística MIA -> NY (aplica solo si el origen contiene "MIA")
    AddLogisticaCaja = Table.AddColumn(AddCubos, "Logistica_Caja_USD", each
        if Text.Contains([origen], "MIA")
        then ([Cubos_Caja] * FleteKg) + HandlingCaja
        else 0, type number),

    // 7. Calcular costo landed NY por tallo
    AddCostoLanded = Table.AddColumn(AddLogisticaCaja, "Costo_Landed_Tallo", each
        Number.Round([costo_finca_tallo] + ([Logistica_Caja_USD] / [tallos_caja]), 4), type number),

    // 8. Calcular precios de venta (MIA / NY), totales por caja y ganancia bruta
    AddPrecioMIA = Table.AddColumn(AddCostoLanded, "Precio_MIA_Tallo", each
        if Text.Contains([origen], "MIA")
        then Number.Round([costo_finca_tallo] / (1 - GPM), 3)
        else null, type number),
    AddTotalCajaMIA = Table.AddColumn(AddPrecioMIA, "Total_Caja_MIA_USD", each
        if [Precio_MIA_Tallo] <> null
        then Number.Round([Precio_MIA_Tallo] * [tallos_caja], 2)
        else null, type number),

    AddPrecioVenta = Table.AddColumn(AddTotalCajaMIA, "Precio_NY_Tallo", each
        Number.Round([Costo_Landed_Tallo] / (1 - GPM), 3), type number),
    AddTotalCajaNY = Table.AddColumn(AddPrecioVenta, "Total_Caja_NY_USD", each
        Number.Round([Precio_NY_Tallo] * [tallos_caja], 2), type number),
    AddMargenCaja = Table.AddColumn(AddTotalCajaNY, "Ganancia_Caja_USD", each
        Number.Round(([Precio_NY_Tallo] - [Costo_Landed_Tallo]) * [tallos_caja], 2), type number)
in
    AddMargenCaja