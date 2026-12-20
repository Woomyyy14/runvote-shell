cat <<'EOF' > README.md
# RunVote — Système de gestion de sondages en Bash / AWK

Interface interactive en ligne de commande (shell restreint) permettant de créer, gérer et participer à des sondages en local, avec validation calendaire, exportation des statistiques au format PDF et journalisation des activités.

Projet réalisé dans le cadre de la Licence 3 Informatique — *Systèmes et Réseaux* (Université Bourgogne Europe).

## Fonctionnalités

* **Gestion des sondages**
  * `newvote` : création interactive (question, type unique `U` ou multiple `M`, date limite validée au format `AAAA-MM-JJ`, propositions).
  * `editvote <idvote>` : modification des paramètres d'un sondage (auteur uniquement, bloqué si des votes existent déjà).
  * `closevote <idvote>` : clôture manuelle d'un sondage avant échéance (auteur uniquement).
  * `rmvote <idvote>` : suppression d'un sondage sans vote enregistré (auteur uniquement, avec confirmation `O/n`).
  * `catvote <idvote>` : affichage des détails et propositions d'un sondage.
* **Participation et consultation**
  * `repvote [-m] <idvote> <rep>` : enregistrement ou modification (`-m`) d'un vote (insensible à la casse, choix séparés par `,` en mode multiple).
  * `lsvote <motif>` : recherche de sondages par auteur ou mot-clé dans la question.
  * `resultvote <idvote>` : dépouillement en direct et histogramme ASCII dans le terminal.
* **Export PDF et audit**
  * `statvote <idvote>` : export des statistiques détaillées d'un sondage en PDF (`stat_vote_<ID>.pdf`).
  * `sysvote` : export du bilan global de la plateforme en PDF (`stat_systeme.pdf`).
  * `logvote [filtre]` : consultation et filtrage du journal d'activité horodaté (`runvote.log`).
* **Interface** : `help` (aide formatée), `exit | quit | bye`.

## Architecture des données

Les données sont stockées localement (non versionnées via `.gitignore`) :
* `votes.db` : `ID:Auteur:TypeVote:DateFin:Question:Propositions`
* `reponses.db` : `ID:NomUtilisateur:ReponseChoisie`
* `runvote.log` : `[AAAA-MM-JJ HH:MM:SS] [USER] Description`

## Prérequis

* Environnement Linux / Bash
* Outils GNU : `awk`, `grep`, `date`, `tr`, `wc`
* `libreoffice` (utilisé en mode `--headless` pour l'export PDF)

## Utilisation

```bash
chmod +x runvote.sh
./runvote.sh
