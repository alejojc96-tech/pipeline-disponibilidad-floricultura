/* ============================================================================
   Proyecto: Pipeline de Disponibilidad, Variación Histórica y Costos Landed
   Archivo:  power_query/02_price_list_salida.pq
   Propósito: Generar la vista comercial final (4_PriceList) a partir de la
              consulta de cálculo (3_Calculation), filtrando precios válidos,
              ocultando costos/márgenes internos y estandarizando etiquetas.

   Dependencia:
     - Consulta previa: 3_Calculation (salida de 01_disponibilidades_limpieza.pq).

   Reglas aplicadas:
     - Filtra filas con Precio_NY_Tallo no nulo y mayor que 0.
     - Proyecta únicamente columnas aptas para uso comercial (sin exponer
       costo_finca_tallo, Costo_Landed_Tallo ni Ganancia_Caja_USD).
     - Renombra campos a formato legible para lista de precios.
   ============================================================================ */

let
    Origen = #"3_Calculation",
    FilasValidas = Table.SelectRows(Origen, each ([Precio_NY_Tallo] <> null and [Precio_NY_Tallo] > 0)),
    ColumnasComerciales = Table.SelectColumns(FilasValidas, {
        "origen",
        "finca",
        "categoria",
        "variedad",
        "grado",
        "tipo_caja",
        "tallos_caja",
        "Precio_MIA_Tallo",
        "Total_Caja_MIA_USD",
        "Precio_NY_Tallo",
        "Total_Caja_NY_USD",
        "es_promocion"
    }),
    Renombrar = Table.RenameColumns(ColumnasComerciales, {
        {"origen", "Origen"},
        {"finca", "Finca"},
        {"categoria", "Categoria"},
        {"variedad", "Variedad"},
        {"grado", "Grado"},
        {"tipo_caja", "Tipo Caja"},
        {"tallos_caja", "Tallos por Caja"},
        {"Precio_MIA_Tallo", "Precio MIA Tallo (USD)"},
        {"Total_Caja_MIA_USD", "Total Caja MIA (USD)"},
        {"Precio_NY_Tallo", "Precio NY Tallo (USD)"},
        {"Total_Caja_NY_USD", "Total Caja NY (USD)"},
        {"es_promocion", "Promo"}
    })
in
    Renombrar