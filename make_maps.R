#!/usr/bin/env Rscript
# Maps for the Managalas Conservation Area (MCA) Target 4 report.
#
# Needs (all git-ignored, see README):
#   data/mca/managalas_wdpa.geojson        MCA boundary (WDPA 555651673)
#   data/base/gadm41_PNG_1.json            PNG provinces (GADM 4.1)
#   data/base/PNG_elv_msk.tif              elevation, 30 arc-seconds (geodata)
#   data/base/places.json                  place names (OpenStreetMap Nominatim)
#   data/fabdem/*_FABDEM_V1-2.tif          optional: FABDEM v1.2 30 m tiles; used for
#                                          the close-up maps (2 and 4) and the MCA's
#                                          elevation range when present
#   output/MCA_target4_ranked.csv          from run_mca.R
#   output/MCA_gbif_records_audit.csv      from audit_mca_records.R
#   output/MCA_blurred_records.csv         from audit_mca_blurred.R
#
# Output: output/maps/map1_location.png ... map4_results.png

invisible(suppressWarnings(Sys.setlocale("LC_CTYPE", "C.UTF-8")))
suppressPackageStartupMessages({
  library(ggplot2); library(sf); library(terra); library(ggrepel)
})
sf_use_s2(FALSE)
dir.create("output/maps", recursive = TRUE, showWarnings = FALSE)

utm <- 32755
col_mca <- "#1b5e20"; col_buf <- "#1b5e20"; col_sea <- "#dfeaf2"
col_in <- "#c62828"; col_near <- "#1565c0"; col_removed <- "#6d4c41"

mca <- st_read("data/mca/managalas_wdpa.geojson", quiet = TRUE) |> st_make_valid() |>
  st_union() |> st_sf(geometry = _)
buf <- st_transform(st_buffer(st_transform(mca, utm), 25000), 4326)
prov <- st_read("data/base/gadm41_PNG_1.json", quiet = TRUE)
dem <- rast("data/base/PNG_elv_msk.tif")
# FABDEM (forests and buildings removed Copernicus DEM, 30 m): bare-earth
# terrain for the close-up maps. Sea is stored as 0 or no data; both are masked.
fab_files <- list.files("data/fabdem", pattern = "FABDEM.*\\.tif$", full.names = TRUE)
fab <- NULL
if (length(fab_files)) {
  fab <- if (length(fab_files) == 1) rast(fab_files) else mosaic(sprc(lapply(fab_files, rast)))
  fab <- classify(fab, cbind(-Inf, 0, NA), right = TRUE)
  ev <- extract(fab, vect(mca), fun = NULL)[[2]]
  q <- quantile(ev, c(0, 0.05, 0.5, 0.95, 1), na.rm = TRUE)
  writeLines(sprintf("MCA elevation (FABDEM 30 m): min %.0f m, 5%% %.0f m, median %.0f m, 95%% %.0f m, max %.0f m",
                     q[1], q[2], q[3], q[4], q[5]), "output/maps/mca_elevation.txt")
  message(readLines("output/maps/mca_elevation.txt"))
}

pl <- jsonlite::read_json("data/base/places.json")
place <- function(key, label) {
  p <- pl[[key]]; data.frame(label = label, lon = as.numeric(p$lon), lat = as.numeric(p$lat))
}
towns <- rbind(place("Popondetta, Oro, Papua New Guinea", "Popondetta"),
               place("Buna, Oro, Papua New Guinea", "Buna"),
               place("Kokoda, Oro, Papua New Guinea", "Kokoda"),
               place("Afore, Oro, Papua New Guinea", "Afore"),
               place("Embi, Oro, Papua New Guinea", "Embi"))

# Terrain: hillshade blended with a soft green-to-brown elevation tint.
terrain_df <- function(xmin, xmax, ymin, ymax, src = dem, agg = 1) {
  r <- crop(src, ext(xmin, xmax, ymin, ymax))
  if (agg > 1) r <- aggregate(r, agg, fun = "mean", na.rm = TRUE)
  sl <- terrain(r, "slope", unit = "radians"); as <- terrain(r, "aspect", unit = "radians")
  hs <- shade(sl, as, angle = 40, direction = 315)
  d <- as.data.frame(c(r, hs), xy = TRUE, na.rm = FALSE)
  names(d) <- c("x", "y", "elev", "hs")
  d <- d[!is.na(d$elev), ]
  pal <- colorRamp(c("#eef3e2", "#d9e4c3", "#c4d3a4", "#d8c9a3", "#c9b28a", "#ffffff"))
  e <- pmin(pmax(d$elev, 0), 3000) / 3000
  base <- pal(e^0.6) / 255
  h <- ifelse(is.na(d$hs), 0.7, (d$hs - min(d$hs, na.rm = TRUE)) /
                diff(range(d$hs, na.rm = TRUE)))
  k <- 0.55 + 0.45 * h
  d$fill <- rgb(pmin(base[, 1] * k, 1), pmin(base[, 2] * k, 1), pmin(base[, 3] * k, 1))
  d
}

theme_map <- function() {
  theme_minimal(base_size = 9) +
    theme(panel.background = element_rect(fill = col_sea, colour = NA),
          panel.grid = element_line(colour = "#ffffff66", linewidth = 0.2),
          axis.title = element_blank(), axis.text = element_text(colour = "grey40", size = 7),
          plot.title = element_text(face = "bold", size = 11),
          plot.subtitle = element_text(colour = "grey25", size = 8.5),
          plot.caption = element_text(colour = "grey40", size = 6.5, hjust = 0),
          legend.position = "bottom", legend.title = element_blank(),
          legend.text = element_text(size = 8))
}
scalebar <- function(x, y, km, lat = y) {
  dx <- km / (111.32 * cos(lat * pi / 180))
  list(annotate("segment", x = x, xend = x + dx, y = y, yend = y, linewidth = 0.8),
       annotate("text", x = x + dx / 2, y = y, label = paste(km, "km"), vjust = -0.6, size = 2.6))
}
save_map <- function(p, file, w = 16, h = 14) {
  ggsave(file.path("output/maps", file), p, width = w, height = h, units = "cm",
         dpi = 220, device = ragg::agg_png, bg = "white")
}

# Records -------------------------------------------------------------------
mca_list <- read.csv("output/MCA_target4_ranked.csv", stringsAsFactors = FALSE)
rec <- read.csv("output/MCA_gbif_records_audit.csv", stringsAsFactors = FALSE)
rec$inside <- as.logical(rec$inside)
removed_sp <- mca_list$scientific_name[mca_list$evidence %in% "Mislocated record removed"]
blurred_sp <- mca_list$scientific_name[mca_list$evidence %in% "Confirmed by field observation"]
rec$status <- ifelse(rec$species %in% removed_sp, "Removed: mislocated",
               ifelse(rec$species %in% blurred_sp, "Location blurred",
               ifelse(rec$inside, "Inside the MCA", "Within 25 km")))
cls <- mca_list$class[match(rec$species, mca_list$scientific_name)]
rec$group <- c(MAGNOLIOPSIDA = "Trees and shrubs", ACTINOPTERYGII = "Freshwater fishes",
               INSECTA = "Butterfly", AVES = "Bird", AMPHIBIA = "Frogs")[cls]

# Map 1: location -----------------------------------------------------------
oro <- prov[prov$NAME_1 == "Oro", ]
pc <- data.frame(NAME_1 = c("Oro Province", "Central", "Morobe", "Milne Bay"),
                 X = c(147.75, 146.2, 146.5, 150.2), Y = c(-8.25, -8.7, -7.2, -10.45))
pm <- place("Port Moresby, Papua New Guinea", "Port Moresby")
m1 <- ggplot() +
  geom_sf(data = prov, fill = "#f4f1ea", colour = "grey60", linewidth = 0.2) +
  geom_sf(data = oro, fill = "#e3ead2", colour = "grey35", linewidth = 0.35) +
  geom_sf(data = mca, fill = col_mca, colour = col_mca, linewidth = 0.3) +
  geom_text(data = pc, aes(X, Y, label = NAME_1), size = 2.8, colour = "grey30", fontface = "italic") +
  geom_point(data = rbind(pm, towns[towns$label == "Popondetta", ]), aes(lon, lat), size = 1.2) +
  geom_text(data = pm, aes(lon, lat, label = label), size = 2.6, hjust = 1.12, vjust = 0.4) +
  geom_text(data = towns[towns$label == "Popondetta", ], aes(lon, lat, label = label),
            size = 2.6, hjust = -0.15, vjust = -0.2) +
  annotate("label", x = 151.6, y = -8.75, label = "Managalas\nConservation Area", size = 2.8,
           colour = col_mca, fontface = "bold", label.size = 0, fill = "#ffffffcc") +
  annotate("segment", x = 150.75, xend = 148.65, y = -8.85, yend = -9.1, colour = col_mca,
           linewidth = 0.4, arrow = arrow(length = unit(1.5, "mm"))) +
  coord_sf(xlim = c(140.8, 156.2), ylim = c(-11.8, -1.2), expand = FALSE) +
  scalebar(150.5, -11.2, 200) +
  labs(title = "Where the MCA is",
       subtitle = "The Managalas Conservation Area (2,133 km²) lies on the Managalas Plateau in Oro Province.",
       caption = "Boundaries: WDPA site 555651673; GADM 4.1 provinces.") +
  theme_map()
save_map(m1, "map1_location.png", h = 12.5)

# Map 2: records found ------------------------------------------------------
ex <- c(147.72, 148.92, -9.76, -8.56)
td <- if (is.null(fab)) terrain_df(ex[1], ex[2], ex[3], ex[4]) else
  terrain_df(ex[1], ex[2], ex[3], ex[4], src = fab, agg = 4)
terrain_note <- if (is.null(fab)) "Terrain: 1 km elevation grid." else "Terrain: FABDEM v1.2 (30 m, shown at ~120 m)."
base_detail <- function() {
  list(geom_raster(data = td, aes(x, y, fill = fill)), scale_fill_identity(),
       geom_sf(data = buf, fill = NA, colour = col_buf, linewidth = 0.4, linetype = "22"),
       geom_sf(data = mca, fill = "#1b5e2014", colour = col_mca, linewidth = 0.7),
       geom_point(data = towns, aes(lon, lat), shape = 15, size = 1.3, colour = "grey15"),
       geom_text(data = towns, aes(lon, lat, label = label), size = 2.6, hjust = -0.15,
                 vjust = -0.3, colour = "grey15"),
       coord_sf(xlim = ex[1:2], ylim = ex[3:4], expand = FALSE),
       scalebar(ex[1] + 0.06, ex[3] + 0.06, 20))
}
r2 <- rec
r2$where <- ifelse(r2$inside, "Inside the MCA", "Within 25 km")
m2 <- ggplot() + base_detail() +
  geom_point(data = r2, aes(lon, lat, colour = where), size = 1.9, alpha = 0.85) +
  scale_colour_manual(values = c("Inside the MCA" = col_in, "Within 25 km" = col_near)) +
  annotate("text", x = 148.33, y = -9.53, label = "MCA boundary", colour = col_mca,
           size = 2.6, fontface = "bold") +
  annotate("text", x = 148.62, y = -9.71, label = "25 km buffer", colour = col_mca, size = 2.4) +
  labs(title = "Step 2: GBIF records found in and around the MCA",
       subtitle = sprintf("%d records of %d PNG Target 4 species fell inside the MCA or within 25 km of it.",
                          nrow(r2), length(unique(r2$species))),
       caption = paste("GBIF specimens and observations, retrieved 31 Dec 2026.", terrain_note, "\nSeveral records can share one point.")) +
  theme_map()
save_map(m2, "map2_records.png")

# Map 3: record review ------------------------------------------------------
ex3 <- c(146.6, 148.95, -9.95, -8.45)
td3 <- terrain_df(ex3[1], ex3[2], ex3[3], ex3[4])
mis <- rec[rec$status == "Removed: mislocated", ]
mis <- mis[!duplicated(mis$species), ]
lab_place <- rbind(place("Aroa River, Central, Papua New Guinea", "Aroa River"),
                   place("Brown River, Central, Papua New Guinea", "Brown River"))
mis$to <- ifelse(mis$species == "Goura scheepmakeri", "Aroa River", "Brown River")
mis <- merge(mis, lab_place, by.x = "to", by.y = "label", suffixes = c("", "_lab"))
mis$label <- ifelse(mis$species == "Goura scheepmakeri",
                    "Southern crowned pigeon\nplaced inside the MCA;\nlabel says Aroa River",
                    "Millettia velvetina\nplaced near the MCA;\nlabel says Brown River")
bl <- read.csv("output/MCA_blurred_records.csv", stringsAsFactors = FALSE)
bl <- bl[bl$scientific_name == "Ornithoptera alexandrae" & !is.na(bl$unc_km) & bl$unc_km < 50, ]
bl <- bl[!duplicated(bl$key), ]
bl_pts <- rec[rec$species == "Ornithoptera alexandrae" & rec$inside, c("lon", "lat")]
circ <- st_transform(st_buffer(st_transform(st_as_sf(bl_pts, coords = c("lon", "lat"), crs = 4326), utm),
                               31254), 4326)
m3 <- ggplot() +
  geom_raster(data = td3, aes(x, y, fill = fill)) + scale_fill_identity() +
  geom_sf(data = circ, fill = "#f9a82512", colour = "#ef6c00", linewidth = 0.35, linetype = "dashed") +
  geom_sf(data = buf, fill = NA, colour = col_buf, linewidth = 0.35, linetype = "22") +
  geom_sf(data = mca, fill = "#1b5e2014", colour = col_mca, linewidth = 0.7) +
  geom_point(data = bl_pts, aes(lon, lat), colour = "#ef6c00", size = 1.8) +
  geom_curve(data = mis, aes(x = lon, y = lat, xend = lon_lab, yend = lat_lab), curvature = 0.25,
             colour = col_removed, linewidth = 0.5, arrow = arrow(length = unit(2, "mm"))) +
  geom_point(data = mis, aes(lon, lat), shape = 4, stroke = 1.2, size = 2.6, colour = col_removed) +
  geom_point(data = mis, aes(lon_lab, lat_lab), shape = 21, fill = "white", colour = col_removed, size = 2.2) +
  geom_label_repel(data = mis, aes(lon_lab, lat_lab, label = label), size = 2.5, colour = col_removed,
                   fill = "#ffffffdd", label.size = 0.2, nudge_y = c(0.38, -0.5), nudge_x = c(0.1, 0.35),
                   min.segment.length = 0, seed = 2) +
  annotate("label", x = 148.62, y = -9.86, size = 2.5, colour = "#bf5600", fill = "#ffffffdd",
           label.size = 0.2, label = "Queen Alexandra's birdwing:\niNaturalist locations blurred\nby ~31 km (dashed circles)") +
  geom_point(data = pm, aes(lon, lat), shape = 15, size = 1.3) +
  geom_text(data = pm, aes(lon, lat, label = label), size = 2.6, hjust = 1.12, vjust = 0.4) +
  coord_sf(xlim = ex3[1:2], ylim = ex3[3:4], expand = FALSE) +
  scalebar(ex3[1] + 0.08, ex3[3] + 0.07, 50) +
  labs(title = "Step 3: checking each record against its label",
       subtitle = "Two records were placed in or near the MCA by mistake; their labels name places in Central Province.",
       caption = "× = where GBIF placed the record; ○ = the place named on the specimen label. Birdwing confirmed separately by field observation.") +
  theme_map()
save_map(m3, "map3_review.png", h = 13)

# Map 4: results ------------------------------------------------------------
kept <- rec[rec$status %in% c("Inside the MCA", "Within 25 km"), ]
area_of <- function(loc) {
  loc <- ifelse(is.na(loc), "", loc)
  ifelse(grepl("Sibium Mountains|Akupe|Ulabe", loc), "Sibium Mountains",
  ifelse(grepl("Siurane|Toma|Managalase|Inota|Hydrographers", loc, ignore.case = TRUE), "Managalase villages &\nHydrographers Range",
  ifelse(grepl("Dobodura|Samboga|Sambota|Embi|Amboga", loc), "Dobodura Plain & Embi Lakes",
  ifelse(grepl("Buna|Isaveni|Popondetta|Popundetta|Sangara|Avindo|Auga|Garara|Budi", loc), "Popondetta & Buna streams",
  ifelse(grepl("Kumusi|Ovi", loc), "Kumusi River",
  ifelse(grepl("Obree|Dorobisoro", loc), "Mt Obree (Central Province)", "Other"))))))
}
kept$area <- area_of(kept$locality)
# Pullen 1964 Endiandra latifolia record has no locality text: assign by position.
kept$area[kept$area == "Other" & kept$inside] <- "Managalase villages &\nHydrographers Range"
summ <- do.call(rbind, lapply(split(kept, kept$area), function(d) {
  data.frame(area = d$area[1], lon = median(d$lon), lat = median(d$lat),
             n_sp = length(unique(d$species)),
             yrs = if (all(is.na(suppressWarnings(as.numeric(d$year))))) "year not recorded" else
               paste(range(suppressWarnings(as.numeric(d$year)), na.rm = TRUE), collapse = "-"))
}))
summ <- summ[summ$area != "Other", ]
summ$yrs <- sub("^(\\d+)-\\1$", "\\1", summ$yrs)
summ$label <- sprintf("%s\n%d species (%s)", summ$area, summ$n_sp, summ$yrs)
kept$where <- ifelse(kept$inside, "Recorded inside", "Recorded within 25 km")
# Label positions chosen by hand to sit over open ground or sea.
lpos <- data.frame(area = c("Popondetta & Buna streams", "Dobodura Plain & Embi Lakes", "Kumusi River",
                            "Managalase villages &\nHydrographers Range", "Sibium Mountains",
                            "Mt Obree (Central Province)"),
                   lx = c(148.02, 148.72, 147.9, 148.665, 148.42, 147.95), ly = c(-8.62, -8.66, -9.0, -8.925, -9.45, -9.56))
summ <- merge(summ, lpos, by = "area")
m4 <- ggplot() + base_detail() +
  geom_point(data = kept, aes(lon, lat, colour = group, shape = where), size = 2.2, stroke = 0.9) +
  scale_colour_manual(values = c("Trees and shrubs" = "#2e7d32", "Freshwater fishes" = "#1565c0", "Frogs" = "#8e24aa")) +
  scale_shape_manual(values = c("Recorded inside" = 16, "Recorded within 25 km" = 1)) +
  geom_segment(data = summ, aes(x = lx, y = ly, xend = lon, yend = lat), linewidth = 0.3, colour = "grey20") +
  geom_label(data = summ, aes(lx, ly, label = label), size = 2.4, fill = "#ffffffe8", label.size = 0.2) +
  annotate("label", x = 148.9, y = -9.74, hjust = 1, vjust = 0, size = 2.4, fill = "#ffffffe0",
           label.size = 0.2,
           label = "Also confirmed inside by the project team's\nfield observations (not mapped):\nQueen Alexandra's birdwing, Pesquet's parrot") +
  guides(colour = guide_legend(order = 1), shape = guide_legend(order = 2)) +
  labs(title = "Results: where the MCA's priority species were recorded",
       subtitle = "Eight trees were collected on the plateau inside the MCA; most nearby records\ncome from the Popondetta lowlands, and three treefrogs from Mt Obree.",
       caption = paste("Records kept after review. Labels give the number of priority species and the collection years in each area.\n", terrain_note)) +
  theme_map() + theme(legend.box = "vertical", legend.spacing.y = unit(0, "mm"))
save_map(m4, "map4_results.png", h = 15)
cat("Maps written to output/maps\n")
