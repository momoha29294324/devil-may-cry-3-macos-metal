#!/bin/sh
# Donne des ordres au jeu ouvert (DMC3_COMMANDS=1), séparés par des virgules : commande.sh etat ; commande.sh orbes 500, etoile_l 1, vie max
# Tous les ordres : runtime/resume.cpp (Order).
# Le jeu se met en pause quand sa fenêtre est cachée : l ordre passe dès que le joueur y retourne (10 minutes au plus).
dir="${DMC3_HOME:-$HOME/Library/Application Support/DMC3}"
rm -f "$dir/reponse.txt"
printf '%s\n' "$*" | tr ',' '\n' > "$dir/commande.tmp" && mv "$dir/commande.tmp" "$dir/commande.txt"
for i in $(seq 1200); do
    [ -f "$dir/reponse.txt" ] && cat "$dir/reponse.txt" && exit 0
    sleep 0.5
done
rm -f "$dir/commande.txt"
echo "pas de réponse en 10 minutes : ordre annulé"
exit 1
