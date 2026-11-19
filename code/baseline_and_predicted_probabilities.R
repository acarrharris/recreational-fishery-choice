
library(data.table)
library(fst)
library(readr)
library(dplyr)
library(lubridate)
library(stringr)
library(tidyr)
library(here)
library(furrr)
library(future)
library(conflicted)
conflicts_prefer(data.table::month)
options(scipen = 999)

input_dir <- "E:/Lou_projects/new_mrip_data"
output_dir <-"C:/Users/andrew.carr-harris/Desktop/Git/recreational-fishery-choice/data"
new_output_dir<- "C:/Users/andrew.carr-harris/Desktop/Git/recreational-fishery-choice/RDM_integrate"

baseline_choice <- haven::read_dta(
  file.path(new_output_dir, "baseline_choice_probabilities_long.dta")
)

baseline<-baseline_choice

directed_trips <- as.data.table(read_csv(paste0("E:/Lou_projects/groundfishRDM/2027_mgt_cycle/archive for testing 9-11-26/simulation_testing/",
                                                "directed_tips_kim_after_overwrite.csv"), show_col_types = FALSE))
directed_trips<-directed_trips %>%
  dplyr::mutate( 
  cod_open_y1  = dplyr::if_else(cod_bag>0, 1, 0), 
  hadd_open_y1  = dplyr::if_else(hadd_bag>0, 1, 0))
  
# close cod and haddock October 
directed_trips <- directed_trips %>%
  dplyr::mutate(
    cod_bag  = dplyr::if_else(month(date_parsed) ==10 & day(date_parsed)>=15, 0, cod_bag),
    hadd_bag = dplyr::if_else(month(date_parsed) ==10 & day(date_parsed)>=15, 0, hadd_bag), 
    cod_min  = dplyr::if_else(month(date_parsed) ==10 & day(date_parsed)>=15, 100, cod_min),
    hadd_min = dplyr::if_else(month(date_parsed) ==10 & day(date_parsed)>=15, 100, hadd_min), 
  )

directed_trips<-directed_trips %>%
  dplyr::mutate( 
    cod_open_y2  = dplyr::if_else(cod_bag>0, 1, 0), 
    hadd_open_y2  = dplyr::if_else(hadd_bag>0, 1, 0))


parse_date_any <- function(x) {
  data.table::as.IDate(as.Date(
    x,
    tryFormats = c("%d%b%Y", "%Y-%m-%d", "%m/%d/%Y", "%d/%m/%Y")
  ))
}

in_season <- function(date, open, close) {
  d <- lubridate::month(date) * 100 + lubridate::day(date)
  o <- lubridate::month(lubridate::ymd(open))  * 100 + lubridate::day(lubridate::ymd(open))
  cl <- lubridate::month(lubridate::ymd(close)) * 100 + lubridate::day(lubridate::ymd(close))
  if (o <= cl) d >= o & d <= cl else d >= o | d <= cl
}

predict_policy_probabilities <- function(baseline, directed_trips) {
  
  baseline <- data.table::as.data.table(data.table::copy(baseline)) %>% 
    dplyr::mutate(date_parsed = parse_date_any(date))
  
  regs <- data.table::as.data.table(data.table::copy(directed_trips))

  required <- c("group", "alt_name", "date", "mode_string", "open", "p0", "beta_open")
  if (!all(required %in% names(baseline))) stop("Baseline dataset is missing required columns.")
  
  baseline[, date := as.Date(date)]

  # baseline[, projection_date := lubridate::make_date(
  #   projection_year, lubridate::month(date), lubridate::day(date)
  # )]
  # if (anyNA(baseline$projection_date)) stop("Invalid projection dates; check leap-day mapping.")
  # 
  # Regulations repeat across draws; retain one consistent rule per date/mode.
  regs[, date_parsed := as.Date(date_parsed)]
  regs <- unique(regs[, .(
    mode_string = as.character(mode),
    date_parsed = date_parsed,
    cod_open_y2,
    hadd_open_y2, 
    cod_open_y1, 
    hadd_open_y1
    
  )])
  
  if (anyDuplicated(regs[, .(mode_string, date_parsed)])) {
    stop("Scenario open status differs across draws for the same date and mode.")
  }
  if (anyNA(regs)) stop("Scenario regulation table contains missing values.")
  
  baseline <- merge(baseline, regs, by = c("mode_string", "date_parsed"), all.x = TRUE, sort = FALSE)
  
  if (baseline[alt_name %in% c("atlanticcod", "haddock"),
               anyNA(cod_open_y2) | anyNA(hadd_open_y2)]) {
    stop("Scenario regulations do not cover every required cod/haddock date and mode.")
  }
  
  # Change only cod and haddock regulations.
  baseline[, open_y2 := as.integer(open)]
  baseline[alt_name == "atlanticcod", open := cod_open_y1]
  baseline[alt_name == "haddock", open := hadd_open_y1]
  baseline[alt_name == "atlanticcod", open_y2 := cod_open_y2]
  baseline[alt_name == "haddock", open_y2 := hadd_open_y2]
  baseline[, delta_v := beta_open * (open_y2 - open)]
  
  # Numerically stable probability update.
  if (baseline[, anyNA(p0) | any(p0 <= 0 | p0 > 1)]) {
    stop("p0 must be positive and nonmissing; inspect zero/underflow probabilities.")
  }
  baseline[, log_score := log(p0) + delta_v]
  baseline[, score := exp(log_score - max(log_score)), by = group]
  baseline[, p1 := score / sum(score), by = group]
  
  checks <- baseline[, .(
    n_alts = .N,
    n_unique_alts = data.table::uniqueN(alt_name),
    sum_p0 = sum(p0),
    sum_p1 = sum(p1),
    unchanged = all(delta_v == 0),
    max_difference = max(abs(p1 - p0))
  ), by = group]
  
  if (checks[, any(n_alts != 15L | n_unique_alts != 15L |
                   abs(sum_p0 - 1) > 1e-8 | abs(sum_p1 - 1) > 1e-8)]) {
    stop("Choice-set or probability checks failed.")
  }
  if (checks[unchanged == TRUE, any(max_difference > 1e-8)]) {
    stop("Unchanged regulations unexpectedly changed probabilities.")
  }
  
  baseline[, c("log_score", "score") := NULL]
  baseline[]
}


policy_choice <- predict_policy_probabilities(
  baseline = baseline_choice,
  directed_trips = directed_trips
)

cod_haddock_probabilities <- policy_choice[
  alt_name %in% c("atlanticcod", "haddock"),
  .(p0_cod_haddock = sum(p0), p1_cod_haddock = sum(p1)),
  by = .(group, state, mode_string, date_parsed, wp_int)
]


# Validate weights and ensure one row per original choice occasion.
cod_haddock_probabilities <- data.table::as.data.table(cod_haddock_probabilities)

if (anyDuplicated(cod_haddock_probabilities$group)) {
  stop("Expected one combined cod/haddock probability per choice occasion.")
}
if (cod_haddock_probabilities[, any(!is.finite(wp_int) | wp_int < 0)]) {
  stop("Missing, nonfinite, or negative trip weights: resolve before aggregation.")
}
if (cod_haddock_probabilities[
  , any(!is.finite(p0_cod_haddock) | !is.finite(p1_cod_haddock))
]) {
  stop("Missing or nonfinite cod/haddock probabilities.")
}

# Multiply each probability by its baseline trip weight.
cod_haddock_probabilities[, `:=`(
  month = lubridate::month(date_parsed),
  weighted_trips_p0 = wp_int * p0_cod_haddock,
  weighted_trips_p1 = wp_int * p1_cod_haddock
)]

# Aggregate across states and occasions within month and mode.
trip_adjustments <- cod_haddock_probabilities[, .(
  n_occasions = .N,
  total_trip_weight = sum(wp_int),
  predicted_trips_p0 = sum(weighted_trips_p0),
  predicted_trips_p1 = sum(weighted_trips_p1)
), by = .(mode = mode_string, month)]

# A zero baseline cannot support a multiplicative adjustment.
if (trip_adjustments[, any(predicted_trips_p0 <= 0)]) {
  stop("At least one month/mode has no positive baseline predicted trips.")
}

trip_adjustments[, `:=`(
  trip_ratio = predicted_trips_p1 / predicted_trips_p0,
  delta_trips = predicted_trips_p1 - predicted_trips_p0,
  percent_change = 100 * (predicted_trips_p1 / predicted_trips_p0 - 1)
)]

data.table::setorder(trip_adjustments, mode, month)
print(trip_adjustments)
