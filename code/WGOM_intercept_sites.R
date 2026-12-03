# Install once if needed:
# install.packages(c("readr", "dplyr", "ggplot2", "maps"))
packages <- c("readr", "dplyr", "ggplot2", "maps")

#Install only those not already installed
# installed <- packages %in% rownames(installed.packages())
# if (any(!installed)) {
#   install.packages(packages[!installed])
# }

lapply(packages, library, character.only = TRUE)

 
misc_data_cd <- "E:/Lou_projects/groundfishRDM/2027_mgt_cycle/miscellaneous"
wgom_stat_areas <- c("521", "526", "541", "514", "513", "515")

sites <- readr::read_csv(
  file.path(misc_data_cd, "MRIP_COD_ALL_SITE_LIST.csv"),
  name_repair = tolower,
  col_types = readr::cols(
    .default = readr::col_skip(),
    state = readr::col_character(),
    intsite = readr::col_character(),
    nmfs_stat_area = readr::col_character(),
    site_lat = readr::col_double(),
    site_long = readr::col_double()
  )
) |>
  dplyr::mutate(state = toupper(trimws(state)), nmfs_stat_area = trimws(nmfs_stat_area)) |>
  dplyr::filter(state %in% c("ME", "NH", "MA")) |>
  dplyr::mutate(
    site_group = dplyr::if_else(
      state == "NH" | nmfs_stat_area %in% wgom_stat_areas,
      "Western Gulf of Maine associated sites", "Other intercept sites"
    )
  )

state_labels <- data.frame(
  label = c("ME", "NH", "MA"),
  lon = c(-70.1, -71.3, -71.3),
  lat = c(44.25, 43.15, 42.25)
)

plot_sites <- sites |>
  dplyr::filter(dplyr::between(site_lat, -90, 90), dplyr::between(site_long, -180, 180)) |>
  dplyr::distinct(state, intsite, site_lat, site_long, site_group) |>
  # Draw WGOM sites last so they remain visible where sites overlap.
  dplyr::arrange(site_group == "Western Gulf of Maine associated sites")

state_map <- ggplot2::map_data("state") |>
  dplyr::filter(region %in% c("maine", "new hampshire", "massachusetts"))

p <- ggplot2::ggplot() +
  ggplot2::geom_polygon(
    data = state_map, ggplot2::aes(x = long, y = lat, group = group),
    fill = "grey95", colour = "grey65", linewidth = 0.3
  ) +
  ggplot2::geom_text(
    data = state_labels,
    ggplot2::aes(x = lon, y = lat, label = label),
    colour = "grey40", size = 3
  ) +
  ggplot2::geom_point(
    data = plot_sites,
    ggplot2::aes(x = site_long, y = site_lat, colour = site_group),
    shape = 16, size = 1, alpha = 0.85
  ) +
  ggplot2::scale_colour_manual(
    values = c("Western Gulf of Maine associated sites" = "#0072B2", "Other intercept sites" = "#737373"),
    breaks = c("Western Gulf of Maine associated sites", "Other intercept sites")
  ) +
  ggplot2::coord_quickmap(
    xlim = c(-72, -66.8),
    ylim = c(41.2, 45.2),
    expand = FALSE
  ) +
  ggplot2::labs(title = "", colour = NULL) +
  ggplot2::theme_void(base_size = 13) +
  ggplot2::guides(colour = ggplot2::guide_legend(ncol = 1)) +
  ggplot2::theme(
    legend.position = "inside",
    legend.position.inside = c(0.85, 0.45),
    legend.justification = c(1, 0.5),
    legend.background = ggplot2::element_rect(fill = "white", colour = NA), 
    plot.title = ggplot2::element_text(hjust =.8)
  )
p


site_groups <- dplyr::distinct(plot_sites, state, intsite, site_group)

dplyr::count(site_groups, state, site_group, name = "n_sites")

site_groups |>
  dplyr::count(state, intsite, name = "n_groups") |>
  dplyr::filter(n_groups > 1)


# Optional PNG export
ggplot2::ggsave(file.path(misc_data_cd, "mrip_intercept_sites_wgom.png"),
                plot = p, width = 7, height = 8, dpi = 400, bg = "white")