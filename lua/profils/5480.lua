-- Dell Latitude 5480 de Sylvain (Debian 13) : la machine seule, export vers MCDU Web
--
-- Pas de météo ni d'IP publique (aucune requête vers l'extérieur) ; l'export envoie
-- les mesures à MCDU Web (envoyeur et jeton installés dans le compte, 2026-12-12).
return {
    sections = {
        "systeme",
        "cpu",
        "memoire",
        "temperatures",
        "disques",
        "batterie",
        "reseau",
        "vpn",          -- Tailscale
        "horloge",      -- heure UTC et locale
    },
    villes = {},
    ip_publique = false,
    export = {
        envoyeur = "~/.local/lib/mcdu-agent/mcdu_conky_envoi.py",
        mesures = { "uptime", "cpu", "cores", "load", "mem_total", "mem_used",
                    "temp", "fans", "disques", "updates", "batterie" },
    },
}
