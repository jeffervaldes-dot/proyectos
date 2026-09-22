###############################################################
# Estadística Aplicada - Clase 5
# Prueba t para 2 muestras: pareadas e independientes
###############################################################

library(readxl)
library(dplyr)
library(tidyr)

# Carpeta donde están los archivos de la clase (ajustar según el equipo)
ruta_clase <- "C:/Users/jvaldes/OneDrive - Tecnoquimicas/JVB-U/Estadistica Aplicada (Presencial)/Clase 5"

# Nivel de significancia
alpha <- 0.05


###############################################################
### 1. Prueba t para 2 muestras pareadas (relacionadas)
###############################################################
# Archivo en formato long: columnas Voluntario, Prueba (A/B), Valor

datos <- read_excel(file.path(ruta_clase, "datos_long.xlsx"))
head(datos)
str(datos)

# --- Opción 1: armar las columnas A y B con summarise ---
datos_pareados <- datos %>%
  arrange(Voluntario, Prueba) %>%
  group_by(Voluntario) %>%
  summarise(
    A = Valor[Prueba == "A"],
    B = Valor[Prueba == "B"],
    .groups = "drop"
  )
datos_pareados

prueba_t_long <- t.test(datos_pareados$A, datos_pareados$B, paired = TRUE)
prueba_t_long

# --- Opción 2: pasar a formato wide con pivot_wider ---
datos_wide <- datos %>%
  pivot_wider(names_from = Prueba, values_from = Valor)
datos_wide

prueba_t_wide <- t.test(datos_wide$A, datos_wide$B, paired = TRUE)
prueba_t_wide

# Supuesto: las DIFERENCIAS (A - B) deben ser aproximadamente normales
diferencias <- datos_wide$A - datos_wide$B
shapiro.test(diferencias)

# Interpretación
if (prueba_t_wide$p.value < alpha) {
  cat("Pareada: p =", round(prueba_t_wide$p.value, 4),
      "< alpha → se rechaza H0: hay diferencia significativa entre A y B\n")
} else {
  cat("Pareada: p =", round(prueba_t_wide$p.value, 4),
      ">= alpha → no se rechaza H0: no hay evidencia de diferencia entre A y B\n")
}


###############################################################
### 2. Prueba t para 2 muestras independientes
###############################################################

# 2.1 Importar datos long
datos <- read_excel(file.path(ruta_clase, "llenado_long.xlsx"))
head(datos)
str(datos)

# 2.2 Separar grupos
x1 <- datos$Valor[datos$Voluntario == "A"]
x2 <- datos$Valor[datos$Voluntario == "B"]

# 2.3 Supuesto de normalidad en cada grupo
shapiro.test(x1)
shapiro.test(x2)

# 2.4 Prueba de igualdad de varianzas (F de Fisher)
prueba_var <- var.test(x1, x2)
prueba_var

# 2.5 Prueba t según resultado de var.test
varianzas_iguales <- prueba_var$p.value > alpha

if (varianzas_iguales) {
  cat("Varianzas iguales → usando var.equal = TRUE (t de Student)\n")
} else {
  cat("Varianzas diferentes → usando var.equal = FALSE (t de Welch)\n")
}

resultado <- t.test(x1, x2,
                    var.equal = varianzas_iguales,
                    alternative = "two.sided",
                    mu = 0,
                    conf.level = 1 - alpha)
resultado

# Interpretación
if (resultado$p.value < alpha) {
  cat("Independientes: p =", round(resultado$p.value, 4),
      "< alpha → se rechaza H0: las medias de A y B son diferentes\n")
} else {
  cat("Independientes: p =", round(resultado$p.value, 4),
      ">= alpha → no se rechaza H0: no hay evidencia de diferencia entre medias\n")
}
