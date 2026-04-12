#!/bin/bash

# Definir o diretório do script e o diretório raiz do projeto
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVER_CONFIG="${PROJECT_ROOT}/servers.conf"

# Verificar dependência do dialog
command -v dialog &>/dev/null || {
 echo "Erro: 'dialog' não está instalado. Instale com: sudo apt install dialog"
 exit 1
}

# Opções SSH seguras (evita MITM e timeout)
SSH_OPTS="-o StrictHostKeyChecking=ask -o ConnectTimeout=10"

# Arrays globais para compartilhar dados entre funções
declare -a SERVERS_ARRAY
declare -a VALID_LINES_ARRAY
declare -a LINE_NUMBERS_ARRAY

# Função para extrair host e porta de user@host:port
parse_ssh_address() {
 local addr="$1"
 local host="${addr%%:*}"
 local port="${addr#*:}"

 if [[ "$addr" == *:* && "$port" =~ ^[0-9]+$ ]]; then
 echo "$host" "$port"
 else
 echo "$host" ""
 fi
}

# Função para construir o comando SSH com ou sem porta
build_ssh_cmd() {
 local address="$1"
 local host port ssh_cmd

 read -r host port <<< "$(parse_ssh_address "$address")"

 ssh_cmd="ssh $SSH_OPTS"
 if [[ -n "$port" ]]; then
 ssh_cmd="$ssh_cmd -p $port"
 fi
 ssh_cmd="$ssh_cmd $host"

 echo "$ssh_cmd"
}

# Função para carregar servidores do arquivo de configuração
load_servers() {
 SERVERS_ARRAY=()
 VALID_LINES_ARRAY=()
 LINE_NUMBERS_ARRAY=()

 if [ ! -f "$SERVER_CONFIG" ]; then
 return 1
 fi

 index=1
 line_num=0
 while IFS= read -r line; do
 ((line_num++))
 [[ -z "$line" || "$line" =~ ^# ]] && continue
 address=$(echo "$line" | cut -d',' -f1)
 description=$(echo "$line" | cut -d',' -f2-)
 read -r host port <<< "$(parse_ssh_address "$address")"
 if [[ -n "$port" ]]; then
 display="$host:$port (${description:-Sem descrição})"
 else
 display="$host (${description:-Sem descrição})"
 fi
 SERVERS_ARRAY+=("$index" "$display")
 VALID_LINES_ARRAY+=("$line")
 LINE_NUMBERS_ARRAY+=("$line_num")
 ((index++))
 done <"$SERVER_CONFIG"

 [ ${#SERVERS_ARRAY[@]} -eq 0 ] && return 1
 return 0
}

# Função para exibir o menu principal
show_main_menu() {
 dialog --clear --backtitle "Gerenciador SSH" \
 --title "Menu Principal" \
 --cancel-label "Fechar" \
 --menu "Escolha uma opção:" 15 50 4 \
 "1" "Conectar a um servidor" \
 "2" "Adicionar novo servidor" \
 "3" "Editar servidor existente" \
 "4" "Remover servidor" \
 "5" "Listar servidores" 2>/tmp/menu_choice

 dialog_rc=$?
 choice=$(cat /tmp/menu_choice)
 rm -f /tmp/menu_choice

 if [ $dialog_rc -eq 1 ]; then
 dialog --clear --backtitle "Gerenciador SSH" \
 --title "Sair" \
 --yesno "Deseja realmente sair?" 8 40
 if [ $? -eq 0 ]; then
 clear && exit 0
 fi
 fi

 case $choice in
 1) connect_to_server ;;
 2) add_server ;;
 3) edit_server ;;
 4) remove_server ;;
 5) list_servers ;;
 esac
}

# Função para conectar a um servidor
connect_to_server() {
 if ! load_servers; then
 dialog --msgbox "Nenhum servidor configurado ainda." 8 40
 show_main_menu
 return
 fi

 dialog --clear --backtitle "Gerenciador SSH" \
 --title "Conectar a Servidor" \
 --cancel-label "Voltar" \
 --menu "Escolha um servidor para conectar:" 20 60 10 "${SERVERS_ARRAY[@]}" 2>/tmp/server_choice

 selected_index=$(cat /tmp/server_choice)
 rm -f /tmp/server_choice

 if [ -z "$selected_index" ]; then
 show_main_menu
 return
 fi

 selected_entry="${VALID_LINES_ARRAY[$((selected_index - 1))]}"
 selected_address=$(echo "$selected_entry" | cut -d',' -f1)

 clear
 ssh_cmd=$(build_ssh_cmd "$selected_address")
 echo "Conectando a $selected_address..."
 eval "$ssh_cmd"
 echo "Conexão encerrada. Pressione Enter para continuar..."
 read -r
 show_main_menu
}

# Função para adicionar um novo servidor
add_server() {
 dialog --clear --backtitle "Gerenciador SSH" \
 --title "Adicionar Novo Servidor" \
 --inputbox "Digite o endereço SSH (user@host ou user@host:porta):" 10 60 2>/tmp/new_server_address

 new_server_address=$(cat /tmp/new_server_address)
 rm -f /tmp/new_server_address

 if [ -z "$new_server_address" ]; then
 show_main_menu
 return
 fi

 dialog --clear --backtitle "Gerenciador SSH" \
 --title "Adicionar Novo Servidor" \
 --inputbox "Digite uma descrição para o servidor (opcional):" 10 60 2>/tmp/new_server_description

 new_server_description=$(cat /tmp/new_server_description)
 rm -f /tmp/new_server_description

 if [ -z "$new_server_description" ]; then
 echo "$new_server_address" >>"$SERVER_CONFIG"
 dialog --msgbox "Servidor '$new_server_address' adicionado com sucesso!" 8 40
 else
 echo "$new_server_address,$new_server_description" >>"$SERVER_CONFIG"
 dialog --msgbox "Servidor '$new_server_address' com descrição '$new_server_description' adicionado com sucesso!" 10 60
 fi
 show_main_menu
}

# Função interna para editar servidor por índice do menu
_edit_server_at_index() {
 local edit_choice="$1"
 local old_entry="${VALID_LINES_ARRAY[$((edit_choice - 1))]}"
 local old_address=$(echo "$old_entry" | cut -d',' -f1)
 local old_description=$(echo "$old_entry" | cut -d',' -f2-)
 read -r old_host old_port <<< "$(parse_ssh_address "$old_address")"

 if [[ -n "$old_port" ]]; then
 default_addr="$old_host:$old_port"
 else
 default_addr="$old_host"
 fi

 dialog --clear --backtitle "Gerenciador SSH" \
 --title "Editar Endereço do Servidor" \
 --inputbox "Editar endereço (user@host ou user@host:porta):" 10 60 "$default_addr" 2>/tmp/edited_address

 edited_address=$(cat /tmp/edited_address)
 rm -f /tmp/edited_address

 if [ -z "$edited_address" ]; then
 return
 fi

 dialog --clear --backtitle "Gerenciador SSH" \
 --title "Editar Descrição do Servidor" \
 --inputbox "Editar descrição:" 10 60 "$old_description" 2>/tmp/edited_description

 edited_description=$(cat /tmp/edited_description)
 rm -f /tmp/edited_description

 if [ -z "$edited_description" ]; then
 new_entry="$edited_address"
 else
 new_entry="$edited_address,$edited_description"
 fi

 real_line_num="${LINE_NUMBERS_ARRAY[$((edit_choice - 1))]}"
 sed -i "${real_line_num}s|.*|$new_entry|" "$SERVER_CONFIG"
 dialog --msgbox "Servidor atualizado com sucesso!" 8 40
}

# Função para editar um servidor existente
edit_server() {
 if ! load_servers; then
 dialog --msgbox "Nenhum servidor configurado para editar." 8 40
 show_main_menu
 return
 fi

 dialog --clear --backtitle "Gerenciador SSH" \
 --title "Editar Servidor" \
 --menu "Escolha o servidor para editar:" 20 60 10 "${SERVERS_ARRAY[@]}" 2>/tmp/edit_choice

 edit_choice=$(cat /tmp/edit_choice)
 rm -f /tmp/edit_choice

 if [ -z "$edit_choice" ]; then
 show_main_menu
 return
 fi

 _edit_server_at_index "$edit_choice"
 show_main_menu
}

# Função para remover um servidor
remove_server() {
 if ! load_servers; then
 dialog --msgbox "Nenhum servidor configurado para remover." 8 40
 show_main_menu
 return
 fi

 dialog --clear --backtitle "Gerenciador SSH" \
 --title "Remover Servidor" \
 --menu "Escolha o servidor para remover:" 20 60 10 "${SERVERS_ARRAY[@]}" 2>/tmp/remove_choice

 remove_choice=$(cat /tmp/remove_choice)
 rm -f /tmp/remove_choice

 if [ -z "$remove_choice" ]; then
 show_main_menu
 return
 fi

 selected_server_entry="${VALID_LINES_ARRAY[$((remove_choice - 1))]}"
 dialog --yesno "Tem certeza que deseja remover '$selected_server_entry'?" 8 40

 if [ $? -eq 0 ]; then
 real_line_num="${LINE_NUMBERS_ARRAY[$((remove_choice - 1))]}"
 sed -i "${real_line_num}d" "$SERVER_CONFIG"
 dialog --msgbox "Servidor removido com sucesso!" 8 40
 fi

 show_main_menu
}

# Função para listar todos os servidores cadastrados
list_servers() {
 if ! load_servers; then
 dialog --msgbox "Nenhum servidor configurado ainda." 8 40
 show_main_menu
 return
 fi

 dialog --clear --backtitle "Gerenciador SSH" \
 --title "Servidores Cadastrados" \
 --cancel-label "Voltar" \
 --menu "Escolha um servidor para ação:" 20 60 10 "${SERVERS_ARRAY[@]}" 2>/tmp/list_choice

 choice=$(cat /tmp/list_choice)
 rm -f /tmp/list_choice

 if [ -z "$choice" ]; then
 show_main_menu
 return
 fi

 selected_entry="${VALID_LINES_ARRAY[$((choice - 1))]}"
 selected_address=$(echo "$selected_entry" | cut -d',' -f1)

 dialog --clear --backtitle "Gerenciador SSH" \
 --title "Ações para $selected_address" \
 --menu "Escolha uma ação:" 12 50 3 \
 "1" "Conectar" \
 "2" "Editar" \
 "3" "Remover" \
 "4" "Voltar" 2>/tmp/action_choice

 action=$(cat /tmp/action_choice)
 rm -f /tmp/action_choice

 case $action in
 1) # Conectar
 clear
 ssh_cmd=$(build_ssh_cmd "$selected_address")
 echo "Conectando a $selected_address..."
 eval "$ssh_cmd"
 echo "Conexão encerrada. Pressione Enter para continuar..."
 read -r
 list_servers
 ;;
 2) # Editar
 _edit_server_at_index "$choice"
 list_servers
 ;;
 3) # Remover
 dialog --yesno "Tem certeza que deseja remover '$selected_entry'?" 8 40
 if [ $? -eq 0 ]; then
 real_line_num="${LINE_NUMBERS_ARRAY[$((choice - 1))]}"
 sed -i "${real_line_num}d" "$SERVER_CONFIG"
 dialog --msgbox "Servidor removido com sucesso!" 8 40
 fi
 list_servers
 ;;
 *) list_servers ;;
 esac
}

# Início do script
show_main_menu
