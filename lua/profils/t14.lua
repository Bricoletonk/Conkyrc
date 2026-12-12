-- ThinkPad T14 (Debian 13, GNOME) : écran 14" en Full HD, tout est agrandi de 20 %
--
-- Uniquement les informations de la machine : la météo, l'IP publique et
-- l'infrastructure (OPNsense, Proxmox, NAS) sont sur la webapp mcdu-web.
-- Le panneau « infra » ouvrait une connexion SSH vers chaque serveur toutes les
-- 5 s : CrowdSec (scénario ssh-bf) sur OPNsense a fini par bannir le T14.
return {
    echelle = 1.2,
    sections = {
        "systeme",
        "cpu",
        "memoire",
        "temperatures",
        "disques",
        "batterie",
        "reseau",
        "vpn",          -- Tailscale
        "ssh",          -- connexions SSH entrantes
        "lecture",      -- musique en cours (playerctl)
        "horloge",      -- heure UTC et locale
    },
    villes = {},
    ip_publique = false,  -- aucune requête vers l'extérieur
    -- Export vers MCDU Web (2026-12-12) : envoyeur et jeton installés dans le compte
    -- (~/.local/lib/mcdu-agent, ~/.config/mcdu-agent), mêmes mesures que dans le récepteur.
    export = {
        envoyeur = "~/.local/lib/mcdu-agent/mcdu_conky_envoi.py",
        mesures = { "uptime", "cpu", "cores", "load", "mem_total", "mem_used",
                    "temp", "fans", "disques", "updates", "batterie" },
    },
}
