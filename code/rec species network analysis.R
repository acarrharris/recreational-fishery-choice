
library(dplyr)
library(tidyr)
library(readr)
library(pheatmap)
library(dendextend)
library(igraph)
library(fst)

data_cd<- "C:/Users/andrew.carr-harris/Desktop/Git/recreational-fishery-choice/data/"

#------------------------------------------------------------
# 1. Read revised co-occurrence data
#------------------------------------------------------------

subst_long <- haven::read_dta(paste0(data_cd,"wts_matrix_trips_shares.dta"))

dplyr::glimpse(subst_long)

#Standardize species names
clean_species_name <- function(x) {
  x |>
    tolower() |>
    trimws() |>
    gsub("[^a-z0-9]", "", x = _)
}

subst_long <- subst_long %>%
  dplyr::mutate(
    prim1_clean = clean_species_name(prim1_common),
    secondary_clean = clean_species_name(linked_clean)
  ) %>%
  dplyr::filter(
    !is.na(prim1_clean),
    !is.na(secondary_clean),
    prim1_clean != "",
    secondary_clean != ""
  )

#Identify the 15 focal specie
top_targets <- subst_long %>%
  dplyr::distinct(prim1_clean, prim1_common) %>%
  dplyr::arrange(prim1_common)

top_species <- top_targets$prim1_clean

length(top_species)
top_targets

#Restrict both sides to the same 15 species
# cooccur_long <- subst_long %>%
#   dplyr::filter(
#     prim1_clean %in% top_species,
#     secondary_clean %in% top_species
#   )

# cooccur_long %>%
#   dplyr::summarise(
#     n_links = dplyr::n(),
#     n_primary = dplyr::n_distinct(prim1_clean),
#     n_secondary = dplyr::n_distinct(secondary_clean)
#   )

#pair_shares <- cooccur_long %>%
pair_shares <- subst_long %>%
  dplyr::group_by(prim1_clean, secondary_clean) %>%
  dplyr::summarise(
    share = sum(share, na.rm = TRUE),
    .groups = "drop"
  )

directional_df <- pair_shares %>%
  tidyr::complete(
    prim1_clean = top_species,
    secondary_clean = top_species,
    fill = list(share = 0)
  ) %>%
  tidyr::pivot_wider(
    names_from = secondary_clean,
    values_from = share,
    values_fill = 0
  ) %>%
  dplyr::arrange(match(prim1_clean, top_species))

directional_mat <- directional_df %>%
  dplyr::select(-prim1_clean) %>%
  as.matrix()

rownames(directional_mat) <- directional_df$prim1_clean

# Force identical row and column order
directional_mat <- directional_mat[
  top_species,
  top_species,
  drop = FALSE
]

dim(directional_mat)
rownames(directional_mat)
colnames(directional_mat)
diag(directional_mat) <- 0
cooccur_mat <- (directional_mat + t(directional_mat)) / 2
diag(cooccur_mat) <- 0

species_key <- top_targets %>% dplyr::distinct(prim1_clean, prim1_common)

display_names <- species_key$prim1_common[
  match(rownames(cooccur_mat), species_key$prim1_clean)
]

rownames(cooccur_mat) <- display_names
colnames(cooccur_mat) <- display_names

cooccur_dist <- stats::as.dist(1 - cooccur_mat)

hc_cooccur <- stats::hclust(
  cooccur_dist,
  method = "average"
)

plot(
  hc_cooccur,
  main = "Clustering of co-targeted species",
  ylab = "1 - co-occurrence strength",
  xlab = "",
  sub = "",
  hang = -1
)

k <- 5

dend_cooccur <- hc_cooccur %>%
  as.dendrogram() %>%
  dendextend::color_branches(k = k) %>%
  dendextend::set("branches_lwd", 3) %>%
  dendextend::set("labels_cex", 0.9)

plot(
  dend_cooccur,
  main = paste("Co-targeted species groups: k =", k),
  ylab = "Dissimilarity"
)


# Try different k values
k_values <- 3:8

par(mfrow=c(2,3))

for(k in k_values){
  
  dend_cooccur <- hc_cooccur %>%
    as.dendrogram() %>%
    dendextend::color_branches(k = k) %>%
    dendextend::set("branches_lwd", 3) %>%
    dendextend::set("labels_cex", 0.9)
  
  plot(
    dend_cooccur,
    main = paste("Co-targeted species groups: k =", k),
    ylab = "Dissimilarity"
  )
  
}

par(mfrow=c(1,1))

clusters_hc <- stats::cutree(hc_cooccur, k = 5)

annotation <- data.frame(
  cluster = factor(clusters_hc)
)

rownames(annotation) <- names(clusters_hc)

pheatmap::pheatmap(
  cooccur_mat,
  color = grDevices::colorRampPalette(
    c("white", "#fcbba1", "#cb181d", "#67000d")
  )(100),
  breaks = seq(0, 1, length.out = 101),
  cluster_rows = hc_cooccur,
  cluster_cols = hc_cooccur,
  annotation_row = annotation,
  annotation_col = annotation,
  border_color = "grey90",
  main = "Primary-secondary target/caught co-occurrence, k=5",
  angle_col = 45
)

###Network community detection
#------------------------------------------------------------
# Network analysis of co-targeted species
#------------------------------------------------------------

stopifnot(
  !is.null(rownames(cooccur_mat)),
  !is.null(colnames(cooccur_mat))
)

# Extract unique positive species pairs from upper triangle
idx <- which(
  upper.tri(cooccur_mat) & cooccur_mat > 0,
  arr.ind = TRUE
)

edge_data <- data.frame(
  species1 = rownames(cooccur_mat)[idx[, "row"]],
  species2 = colnames(cooccur_mat)[idx[, "col"]],
  weight   = cooccur_mat[idx],
  stringsAsFactors = FALSE
) %>%
  dplyr::arrange(dplyr::desc(weight))

if (nrow(edge_data) == 0) {
  stop(
    "No positive co-occurrence links remain among the focal species. ",
    "Check cooccur_mat and the filtering threshold."
  )
}

# Keep all focal species, including isolated nodes
vertex_data <- data.frame(
  name = rownames(cooccur_mat),
  stringsAsFactors = FALSE
)

g <- igraph::graph_from_data_frame(
  d = edge_data,
  directed = FALSE,
  vertices = vertex_data
)

# Identify isolates
degree_values <- igraph::degree(g)

connected_species <- names(degree_values[degree_values > 0])
isolated_species  <- names(degree_values[degree_values == 0])

# Run Louvain only on connected species
g_connected <- igraph::induced_subgraph(
  g,
  vids = connected_species
)

communities <- igraph::cluster_louvain(
  g_connected,
  weights = igraph::E(g_connected)$weight
)

community_results <- data.frame(
  species = names(igraph::membership(communities)),
  community = as.integer(igraph::membership(communities)),
  stringsAsFactors = FALSE
) %>%
  dplyr::arrange(community, species)

community_summary <- community_results %>%
  dplyr::group_by(community) %>%
  dplyr::summarise(
    n_species = dplyr::n(),
    members = paste(species, collapse = ", "),
    .groups = "drop"
  )

print(community_summary)

if (length(isolated_species) > 0) {
  message(
    "Isolated species with no retained links: ",
    paste(isolated_species, collapse = ", ")
  )
}

# Plot
set.seed(123)

edge_weights <- igraph::E(g_connected)$weight
edge_widths <- 1 + 8 * edge_weights / max(edge_weights)

plot(
  communities,
  g_connected,
  vertex.size = 30,
  vertex.label.cex = .8,
  edge.width = edge_widths,
  main = "Communities of co-targeted species"
)

