"""Build the dashboard's data file from the pipeline outputs.

Reads output/PG_target4_ranked.csv (run_target4.R) and
output/MCA_target4_ranked.csv (run_mca.R) and writes
output/dashboard/png_mca_target4.csv: one row per PNG Target 4 species with
its national scores, a readable taxonomic group and its MCA evidence.
"""
import csv, os

GROUPS = {"MAGNOLIOPSIDA": "Flowering plants (dicots)", "LILIOPSIDA": "Flowering plants (monocots)",
          "ANTHOZOA": "Corals", "ACTINOPTERYGII": "Ray-finned fishes", "CHONDRICHTHYES": "Sharks and rays",
          "MAMMALIA": "Mammals", "AVES": "Birds", "AMPHIBIA": "Amphibians", "GASTROPODA": "Snails and slugs",
          "INSECTA": "Insects", "REPTILIA": "Reptiles", "HOLOTHUROIDEA": "Sea cucumbers", "BIVALVIA": "Bivalves",
          "HYDROZOA": "Hydrozoans", "POLYPODIOPSIDA": "Ferns", "PINOPSIDA": "Conifers", "CYCADOPSIDA": "Cycads",
          "MALACOSTRACA": "Crustaceans", "ARACHNIDA": "Arachnids", "CEPHALOPODA": "Cephalopods",
          "LECANOROMYCETES": "Lichens", "AGARICOMYCETES": "Mushrooms", "SARCOPTERYGII": "Lobe-finned fishes",
          "GNETOPSIDA": "Gnetophytes", "LYCOPODIOPSIDA": "Clubmosses", "BRYOPSIDA": "Mosses",
          "CLITELLATA": "Earthworms", "ONYCHOPHORA": "Velvet worms", "UDEONYCHOPHORA": "Velvet worms",
          "JUNGERMANNIOPSIDA": "Leafy liverworts"}
NATIONAL = ["assessment_id", "rank", "priority", "priority_score", "scientific_name", "common_name", "kingdom",
            "phylum", "group", "family", "category", "criteria", "criteria_version", "year_published",
            "population_trend", "risk_w", "decline_w", "restriction_w", "endemism_w", "n_countries", "endemic",
            "pop_size", "aoo", "eoo", "n_locations", "url"]
MCA = {"site_tier": "mca_tier", "site_tier_label": "mca_tier_label", "site_rank": "mca_rank",
       "evidence": "mca_evidence", "evidence_note": "mca_evidence_note", "n_site": "mca_n_site",
       "n_buffer": "mca_n_buffer", "n_country": "mca_n_country", "site_share": "mca_share",
       "systems": "mca_systems"}

nat = list(csv.DictReader(open("output/PG_target4_ranked.csv", encoding="utf-8")))
mca = {r["assessment_id"]: r for r in csv.DictReader(open("output/MCA_target4_ranked.csv", encoding="utf-8"))}
os.makedirs("output/dashboard", exist_ok=True)
out = open("output/dashboard/png_mca_target4.csv", "w", newline="", encoding="utf-8")
w = csv.DictWriter(out, fieldnames=NATIONAL + list(MCA.values()))
w.writeheader()
for r in nat:
    cls = r.get("class") or ""
    r["group"] = GROUPS.get(cls, cls.capitalize() if cls else r.get("phylum", "").capitalize())
    r["endemic"] = "yes" if r["n_countries"] == "1" else "no"
    row = {k: r.get(k, "") for k in NATIONAL}
    m = mca[r["assessment_id"]]
    row.update({v: m.get(k, "") for k, v in MCA.items()})
    w.writerow(row)
out.close()
print("wrote", len(nat), "rows")
