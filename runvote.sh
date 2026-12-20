#!/bin/bash

# Fonction d'enregistrement dans le journal d'activité
ecrire_log() {
    local horodatage=$(date "+%Y-%m-%d %H:%M:%S")
    echo "[$horodatage] [$USER] $1" >> runvote.log
}

# Fonction de validation d'une date
verifier_date() {
    local d="$1"
    local aujourdhui=$(date +%Y-%m-%d)

    # Vérifier le format exact AAAA-MM-JJ
    if [[ ! "$d" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]
    then
        echo "Erreur : format invalide. Utilisez le format AAAA-MM-JJ (ex: 2026-12-25)."
        return 1
    fi

    # Vérifier que la date existe réellement
    if ! date -d "$d" "+%Y-%m-%d" >/dev/null 2>&1
    then
        echo "Erreur : cette date n'existe pas sur le calendrier."
        return 1
    fi

    # Vérifier qu'elle n'est pas antérieure à aujourd'hui
    if [[ "$d" < "$aujourdhui" ]]
    then
        echo "Erreur : la date de fin ne peut pas être antérieure à aujourd'hui ($aujourdhui)."
        return 1
    fi

    return 0
}

# Fonction de vérification si un sondage existe et charge ses métadonnées
# Usage : charger_sondage <idvote>
charger_sondage() {
    local id="$1"
    if [ -z "$id" ] || [ ! -f votes.db ]
    then
        return 1
    fi

    local ligne
    ligne=$(awk -F ":" -v id="$id" '$1 == id {print; exit}' votes.db)
    if [ -z "$ligne" ]
    then
        return 1
    fi

    local old_ifs=$IFS
    IFS=":"
    read _ S_AUTEUR S_TYPE S_DATEFIN S_QUESTION S_PROPS <<< "$ligne"
    IFS=$old_ifs
    return 0
}

# Fonction permettant d'afficher l'histogramme ASCII d'un sondage
# Usage : afficher_histogramme <idvote> <propositions> <total_voix> [prefixe]
afficher_histogramme() {
    local id="$1"
    local propositions="$2"
    local total="$3"
    local prefixe="$4"

    if [ "$total" = "0" ]
    then
        echo "${prefixe}Aucun vote enregistré pour ce sondage."
        return 0
    fi

    local liste_rep
    liste_rep=$(awk -F ":" -v id="$id" '$1 == id {print $3}' reponses.db | tr ',' '\n')

    local old_ifs=$IFS
    IFS=","
    for prop in $propositions
    do
        local voix
        voix=$(echo "$liste_rep" | grep -F -i -x -c "$prop")
        local pourcentage=$(( (voix * 100) / total ))

        local barre=""
        local i=0
        while [ $i -lt $pourcentage ]
        do
            barre="${barre}#"
            i=$((i + 1))
        done
        echo "${prefixe}$prop : $barre ($pourcentage% - $voix voix)"
    done
    IFS=$old_ifs
}

# Valide et enregistre (ou modifie) un vote
# Usage : traiter_vote <mode: normal|modif> <idvote> <reponse>
traiter_vote() {
    local mode="$1"
    local id="$2"
    local reponse="$3"

    if ! charger_sondage "$id"
    then
        echo "Erreur : le sondage n°$id n'existe pas !"
        return 1
    fi

    local aujourdhui
    aujourdhui=$(date +%Y-%m-%d)
    if [ "$S_DATEFIN" = "CLOS" ] || [[ "$aujourdhui" > "$S_DATEFIN" ]]
    then
        echo "Erreur : ce sondage est clos, il n'est plus possible de voter ou de modifier votre vote."
        return 1
    fi

    local reponse_propre=""
    local reponse_valide=0
    local old_ifs=$IFS
    IFS=","

    if [ "$S_TYPE" = "U" ]
    then
        for choix in $S_PROPS
        do
            if [ "${choix^^}" = "${reponse^^}" ]
            then
                reponse_valide=1
                reponse_propre="$choix"
            fi
        done
    elif [ "$S_TYPE" = "M" ]
    then
        reponse_valide=1
        for rep in $reponse
        do
            local trouve=0
            for choix in $S_PROPS
            do
                if [ "${rep^^}" = "${choix^^}" ]
                then
                    trouve=1
                    if [ -z "$reponse_propre" ]
                    then
                        reponse_propre="$choix"
                    else
                        reponse_propre="$reponse_propre,$choix"
                    fi
                fi
            done
            if [ "$trouve" = "0" ]
            then
                reponse_valide=0
            fi
        done
    fi
    IFS=$old_ifs

    if [ "$reponse_valide" = "0" ]
    then
        echo "Erreur : La ou les réponses saisies ne sont pas valides pour ce sondage."
        return 1
    fi

    touch reponses.db
    local deja_vote
    deja_vote=$(awk -F ":" -v id="$id" -v u="$USER" '$1 == id && $2 == u' reponses.db)

    if [ "$mode" = "modif" ]
    then
        if [ -z "$deja_vote" ]
        then
            echo "Vous ne pouvez pas modifier un vote qui n'existe pas !"
            return 1
        fi
        awk -F ":" -v id="$id" -v u="$USER" '$1 != id || $2 != u' reponses.db > reponses_temp.db
        mv reponses_temp.db reponses.db
        echo "$id:$USER:$reponse_propre" >> reponses.db
        ecrire_log "Modification de son vote sur le sondage n°$id ($reponse_propre)"
        echo "Votre vote a été modifié avec succès."
    else
        if [ -n "$deja_vote" ]
        then
            echo "Vous ne pouvez pas revoter pour un vote auquel vous avez déjà participé !"
            return 1
        fi
        echo "$id:$USER:$reponse_propre" >> reponses.db
        ecrire_log "Vote enregistré sur le sondage n°$id ($reponse_propre)"
        echo "Votre vote a été enregistré."
    fi
}

ecrire_log "Connexion au système runvote"

# Boucle infinie de l'interface
while :
do
    echo -n "runvote> "
    read COMMANDE ARGUMENT
    
    case $COMMANDE in
        help)
            echo "USAGE : runvote.sh"
            echo "Interface interactive de création et de gestion locale de sondages."
            echo ""
            echo "COMMANDES :"
            printf "  %-30s %s\n" "help" "Affiche cette aide détaillée."
            printf "  %-30s %s\n" "newvote" "Crée un nouveau formulaire de sondage (interactif)."
            printf "  %-30s %s\n" "closevote <idvote>" "Clôt un sondage avant sa date limite (auteur uniquement)."
            printf "  %-30s %s\n" "rmvote <idvote>" "Supprime un sondage sans vote enregistré (auteur uniquement)."
            printf "  %-30s %s\n" "editvote <idvote>" "Modifie les paramètres d'un sondage (auteur uniquement)."
            printf "  %-30s %s\n" "catvote <idvote>" "Affiche les détails et propositions d'un sondage."
            printf "  %-30s %s\n" "repvote [-m] <idvote> <rep>" "Vote ou modifie (-m) sa réponse (choix séparés par ',' si M)."
            printf "  %-30s %s\n" "lsvote <motif>" "Recherche des sondages par auteur ou mot-clé."
            printf "  %-30s %s\n" "resultvote <idvote>" "Affiche le dépouillement et l'histogramme ASCII."
            printf "  %-30s %s\n" "statvote <idvote>" "Exporte les statistiques d'un sondage au format PDF."
            printf "  %-30s %s\n" "sysvote" "Exporte les statistiques globales du système au format PDF."
            printf "  %-30s %s\n" "logvote [filtre]" "Affiche le journal d'activité (filtrable par mot-clé/user)."
            printf "  %-30s %s\n" "exit | quit | bye" "Quitte l'interface runvote."
            echo ""
            echo "CONVENTIONS :"
            echo "  <arg> : argument obligatoire | [arg] : argument optionnel"
            ;;

        newvote)
            echo "Création d'un nouveau formulaire de vote"
            echo "Question :"
            read QUESTION

            TYPEVOTE=""
            while [ "$TYPEVOTE" != "U" -a "$TYPEVOTE" != "M" ]
            do
                echo "Type de vote (U=Unique, M=Multiple) :"
                read TYPEVOTE

                if [ "$TYPEVOTE" != "U" -a "$TYPEVOTE" != "M" ]
                then
                    echo "Erreur : saisie invalide. Veuillez entrer U ou M"
                fi
            done

            while true
            do
                echo "Date de fin (format AAAA-MM-JJ, ex: 2026-12-25) :"
                read DATEFIN
                if verifier_date "$DATEFIN"
                then
                    break
                fi
            done
            
            
            PROPOSITIONS="" #Variable pour accumuler les réponses
            NB_PROP=0
            echo "Saisissez les propositions (Entrée à vide pour terminer) :"
            while true
            do
                echo "Proposition $((NB_PROP + 1)) : "
                read PROP

                if [ "$PROP" = "" ]
                then
                    if [ $NB_PROP -ge 2 ]
                    then
                        break
                    else
                        echo "Erreur : Un sondage doit comporter au moins 2 propositions !"
                    fi
                else
                    if [ "$PROPOSITIONS" = "" ]
                    then
                        PROPOSITIONS="$PROP"
                    else
                        PROPOSITIONS="$PROPOSITIONS,$PROP"
                    fi
                    NB_PROP=$((NB_PROP + 1))
                fi
            done
            
            if [ -f votes.db ]
            then
                ID=$(awk -F ":" 'BEGIN {max=0} $1 > max {max=$1} END {print max+1}' votes.db)
            else
                ID=1
            fi
            
            echo "$ID:$USER:$TYPEVOTE:$DATEFIN:$QUESTION:$PROPOSITIONS" >> votes.db
            ecrire_log "Création du sondage n°$ID (Question : '$QUESTION', Fin : $DATEFIN)"
            echo "Vote n°$ID créé avec succès !"
            ;;

        closevote)
            ID=$ARGUMENT

            if [ -z "$ID" ]
            then
                echo "Erreur de syntaxe. Utilisation : closevote <idvote>"
            elif ! charger_sondage "$ID"
            then
                echo "Erreur : le sondage n°$ID n'existe pas !"
            elif [ "$S_AUTEUR" != "$USER" ]
            then
                ecrire_log "Tentative non autorisée de clôture du sondage n°$ID"
                echo "Erreur : vous n'êtes pas l'auteur de ce sondage"
            else
                awk -F ":" -v id="$ID" '$1 != id' votes.db > votes_temp.db
                mv votes_temp.db votes.db
                echo "$ID:$S_AUTEUR:$S_TYPE:CLOS:$S_QUESTION:$S_PROPS" >> votes.db
                ecrire_log "Clôture du sondage n°$ID"
                echo "Sondage n°$ID clos avec succès."
            fi
            ;;

        rmvote)
            set -- $ARGUMENT
            ID=$1

            if [ -z "$ID" ]
            then
                echo "Erreur : vous devez préciser l'ID du sondage à supprimer"
            elif ! charger_sondage "$ID"
            then
                echo "Erreur : le sondage n°$ID n'existe pas !"
            else
                TOUCHES=""
                if [ -f reponses.db ]
                then
                    TOUCHES=$(awk -F ":" -v id="$ID" '$1 == id' reponses.db)
                fi

                if [ "$S_AUTEUR" != "$USER" ]
                then
                    ecrire_log "Tentative non autorisée de suppression du sondage n°$ID"
                    echo "Erreur : Vous n'êtes pas l'auteur de ce sondage (attention à vous)"
                elif [ -n "$TOUCHES" ]
                then
                    echo "Erreur : Impossible de supprimer le sondage, des utilisateurs ont déjà voté !"
                else
                    echo "Êtes-vous sûr de vouloir supprimer le vote $ID ? (O/n)"
                    read CONFIRMATION
                    
                    if [ "$CONFIRMATION" = "O" ]
                    then
                        awk -F ":" -v id="$ID" '$1 != id' votes.db > votes_temp.db
                        mv votes_temp.db votes.db
                        ecrire_log "Suppression du sondage n°$ID"
                        echo "Vote supprimé."
                    fi
                fi
            fi
            ;;

        editvote)
            ID=$ARGUMENT
            if [ -z "$ID" ]
            then
                echo "Erreur : veuillez préciser un N° de sondage !"
            elif ! charger_sondage "$ID"
            then
                echo "Erreur : le sondage n°$ID n'existe pas !"
            elif [ "$USER" != "$S_AUTEUR" ]
            then
                ecrire_log "Tentative non autorisée de modification du sondage n°$ID"
                echo "Erreur : seul l'auteur peut modifier ce sondage"
            else
                TOUCHES=""
                if [ -f reponses.db ]
                then
                    TOUCHES=$(awk -F ":" -v id="$ID" '$1 == id' reponses.db)
                fi

                if [ -n "$TOUCHES" ]
                then
                    echo "Erreur : Impossible de modifier le sondage, des utilisateurs ont déjà voté !"
                else
                    echo "1. Question"
                    echo "2. Type"
                    echo "3. Date de fin"
                    echo "4. Propositions"
                    read CHOIX_MODIF
                    MODIF_OK=1
                    case $CHOIX_MODIF in 
                        1)
                            echo "Nouvelle question :"
                            read S_QUESTION;;
                        2)
                            while true
                            do
                                echo "Nouveau type (U/M) :"
                                read S_TYPE
                                if [ "$S_TYPE" = "U" ] || [ "$S_TYPE" = "M" ]
                                then
                                    break
                                fi
                                echo "Erreur : saisie invalide. Veuillez entrer U ou M"
                            done;;
                        3)
                            while true
                            do
                                echo "Nouvelle date de fin (format AAAA-MM-JJ) :"
                                read S_DATEFIN
                                if verifier_date "$S_DATEFIN"
                                then
                                    break
                                fi
                            done;;
                        4)
                            S_PROPS=""
                            NB_PROP=0
                            while true
                            do
                                echo "Proposition $((NB_PROP + 1)) : "
                                read PROP

                                if [ "$PROP" = "" ]
                                then
                                    if [ $NB_PROP -ge 2 ]
                                    then
                                        break
                                    else
                                        echo "Erreur : Un sondage doit comporter au moins 2 propositions !"
                                    fi
                                else
                                    if [ "$S_PROPS" = "" ]
                                    then
                                        S_PROPS="$PROP"
                                    else
                                        S_PROPS="$S_PROPS,$PROP"
                                    fi
                                    NB_PROP=$((NB_PROP + 1))
                                fi
                            done;;
                        *)
                            echo "Erreur : Choix invalide"
                            MODIF_OK=0;;
                    esac

                    if [ "$MODIF_OK" = "1" ]
                    then
                        awk -F ":" -v id="$ID" '$1 != id' votes.db > votes_temp.db
                        mv votes_temp.db votes.db
                        echo "$ID:$S_AUTEUR:$S_TYPE:$S_DATEFIN:$S_QUESTION:$S_PROPS" >> votes.db
                        ecrire_log "Modification du sondage n°$ID (option $CHOIX_MODIF)"
                        echo "Sondage n°$ID modifié avec succès."
                    fi
                fi
            fi
            ;;

        catvote)
            set -- $ARGUMENT 
            ID=$1

            if [ -z "$ID" ]
            then 
                echo "Erreur : vous devez préciser l'ID du sondage"
            elif ! charger_sondage "$ID"
            then
                echo "Erreur : ce sondage n'existe pas !"
            else
                echo "Sondage n°$ID : "
                echo " ---------------------- "
                echo "Auteur : $S_AUTEUR"
                echo "Question : $S_QUESTION "
                echo "Réponses : $S_PROPS"
            fi
            ;;

        repvote)
            set -- $ARGUMENT

            if [ "$1" = "-m" ]
            then
                if [ -z "$2" ] || [ -z "$3" ]
                then
                    echo "Erreur de syntaxe. Utilisation : repvote -m <idvote> <réponse>"
                else
                    ID="$2"
                    shift 2
                    traiter_vote "modif" "$ID" "$*"
                fi
            else
                if [ -z "$1" ] || [ -z "$2" ]
                then
                    echo "Erreur de syntaxe. Utilisation : repvote [-m] <idvote> <réponse>"
                else
                    ID="$1"
                    shift
                    traiter_vote "normal" "$ID" "$*"
                fi
            fi
            ;;


        lsvote)
            set -- $ARGUMENT
            MOTIF=$*

            if [ -z "$MOTIF" ]
            then
                echo "Erreur : pas d'argument !"
            else
                TEST=$(awk -F ":" -v cible="$MOTIF" 'tolower($2) == tolower(cible) || tolower($5) ~ tolower(cible) {print "Sondage n°" $1 " : " $5 " - Auteur : " $2}' votes.db)
                if [ -n "$TEST" ]
                then
                    echo "$TEST"
                else
                    echo "Erreur : aucune correspondance"
                fi
            fi
            ;;

        resultvote)
            if [ -z "$ARGUMENT" ]
            then
                echo "Erreur de syntaxe. Utilisation : resultvote <idvote>"
            elif ! charger_sondage "$ARGUMENT"
            then
                echo "Erreur : le sondage n°$ARGUMENT n'existe pas !"
            else
                touch reponses.db
                TOTAL=$(awk -v id="$ARGUMENT" -F ":" '$1 == id { n = split($3, choix, ","); total += n} END { print total+0 }' reponses.db)
                echo "Résultats du sondage n°$ARGUMENT : $S_QUESTION"
                afficher_histogramme "$ARGUMENT" "$S_PROPS" "$TOTAL" ""
            fi
            ;;

        statvote)
            ID=$ARGUMENT
            if [ -z "$ID" ]
            then
                echo "Erreur de syntaxe. Utilisation : statvote <idvote>"
            elif ! charger_sondage "$ID"
            then
                echo "Erreur : le sondage n°$ID n'existe pas !"
            else
                touch reponses.db
                NB_VOTANTS=$(awk -F ":" -v id="$ID" '$1 == id { count++ } END { print count+0 }' reponses.db)
                TOTAL=$(awk -F ":" -v id="$ID" '$1 == id { n = split($3, choix, ","); total += n } END { print total+0 }' reponses.db)

                echo "=== RAPPORT STATISTIQUE DU SONDAGE N°$ID ===" > rapport_temp.txt
                echo "Question : $S_QUESTION" >> rapport_temp.txt
                echo "Auteur : $S_AUTEUR" >> rapport_temp.txt
                echo "Type de vote : $S_TYPE | Fin / Statut : $S_DATEFIN" >> rapport_temp.txt
                echo "----------------------------------------------" >> rapport_temp.txt
                echo "Nombre total de votants : $NB_VOTANTS" >> rapport_temp.txt
                echo "Nombre total de voix exprimées : $TOTAL" >> rapport_temp.txt
                echo "" >> rapport_temp.txt
                echo "Détail des résultats :" >> rapport_temp.txt

                afficher_histogramme "$ID" "$S_PROPS" "$TOTAL" "" >> rapport_temp.txt

                libreoffice --headless --convert-to pdf rapport_temp.txt >/dev/null 2>&1
                mv rapport_temp.pdf "stat_vote_$ID.pdf"
                rm -f rapport_temp.txt

                ecrire_log "Génération du rapport PDF stat_vote_$ID.pdf"
                echo "Statistiques générées avec succès dans stat_vote_$ID.pdf"
            fi
            ;;

        sysvote)
            if [ ! -f votes.db ] || [ ! -s votes.db ]
            then
                echo "Erreur : aucun sondage enregistré dans le système."
            else
                touch reponses.db
                AUJOURDHUI=$(date +%Y-%m-%d)
                NB_SONDAGES=$(wc -l < votes.db)
                NB_CLOS=$(awk -F ":" -v today="$AUJOURDHUI" '$4 == "CLOS" || $4 < today { count++ } END { print count+0 }' votes.db)
                NB_OUVERTS=$((NB_SONDAGES - NB_CLOS))
                NB_TOTAL_PARTICIPATIONS=$(wc -l < reponses.db)

                echo "==================================================" > rapport_sys_temp.txt
                echo "       RAPPORT STATISTIQUE GLOBAL DU SYSTÈME      " >> rapport_sys_temp.txt
                echo "==================================================" >> rapport_sys_temp.txt
                echo "Date du rapport : $AUJOURDHUI" >> rapport_sys_temp.txt
                echo "Nombre total de sondages : $NB_SONDAGES (Ouverts : $NB_OUVERTS | Clos : $NB_CLOS)" >> rapport_sys_temp.txt
                echo "Nombre total de participations enregistrées : $NB_TOTAL_PARTICIPATIONS" >> rapport_sys_temp.txt
                echo "" >> rapport_sys_temp.txt


                #Boucle parcourant tous les ID de sondage
                for ID in $(awk -F ":" '{print $1}' votes.db)
                do
                    charger_sondage "$ID"
                    NB_VOTANTS=$(awk -F ":" -v id="$ID" '$1 == id { count++ } END { print count+0 }' reponses.db)
                    TOTAL=$(awk -F ":" -v id="$ID" '$1 == id { n = split($3, choix, ","); total += n } END { print total+0 }' reponses.db)

                    echo "--------------------------------------------------" >> rapport_sys_temp.txt
                    echo "Sondage n°$ID : $S_QUESTION" >> rapport_sys_temp.txt
                    echo "Auteur : $S_AUTEUR | Type : $S_TYPE | Fin / Statut : $S_DATEFIN" >> rapport_sys_temp.txt
                    echo "Votants : $NB_VOTANTS | Voix exprimées : $TOTAL" >> rapport_sys_temp.txt

                    afficher_histogramme "$ID" "$S_PROPS" "$TOTAL" "  - " >> rapport_sys_temp.txt
                    echo "" >> rapport_sys_temp.txt
                done

                libreoffice --headless --convert-to pdf rapport_sys_temp.txt >/dev/null 2>&1
                mv rapport_sys_temp.pdf stat_systeme.pdf
                rm -f rapport_sys_temp.txt

                ecrire_log "Génération du rapport PDF global stat_systeme.pdf"
                echo "Statistiques globales générées avec succès dans stat_systeme.pdf"
            fi
            ;;

        logvote)
            if [ ! -f runvote.log ]
            then
                echo "Aucune activité enregistrée pour le moment."
            elif [ -z "$ARGUMENT" ]
            then
                echo "=== JOURNAL D'ACTIVITÉ DU SYSTÈME ==="
                cat runvote.log
            else
                echo "=== JOURNAL D'ACTIVITÉ (Filtre : $ARGUMENT) ==="
                grep -i "$ARGUMENT" runvote.log || echo "Aucune entrée correspondante."
            fi
            ;;

        exit|quit|bye)
            ecrire_log "Déconnexion du système runvote"
            break 1
            ;;
            
        *)
            echo "Commande inconnue"
            ;;
    esac
done
