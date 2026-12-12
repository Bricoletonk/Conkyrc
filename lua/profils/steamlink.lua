-- Raspberry Pi 4 du Steam Link (Debian 13, labwc) : la machine seule, export vers MCDU Web
--
-- Pas de batterie ni de ventilateur mesurable (sections masquées d'elles-mêmes) ;
-- aucune requête vers l'extérieur ; l'export envoie les mesures à MCDU Web (2026-12-12).
return {
    sections = {
        "systeme",
        "cpu",
        "memoire",
        "temperatures",
        "disques",
        "reseau",
        "horloge",
    },
    coeurs = true,
    villes = {},
    ip_publique = false,
    export = {
        envoyeur = "~/.local/lib/mcdu-agent/mcdu_conky_envoi.py",
        mesures = { "uptime", "cpu", "cores", "load", "mem_total", "mem_used",
                    "temp", "fans", "disques", "updates" },
    },
}
