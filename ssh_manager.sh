#!/bin/bash

# Definir o diretório do script e o diretório raiz do projeto
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" &>/dev/null && pwd)"
export PROJECT_ROOT

# Definir caminhos de arquivos relativos à raiz do projeto
SERVER_CONFIG="${PROJECT_ROOT}/servers.conf" # Caminho para o arquivo de configuração dos servidores

# Função para exibir o menu principal
show_main_menu() {
  dialog --clear --backtitle "Gerenciador SSH" \
    --title "Menu Principal" \
    --menu "Escolha uma opção:" 15 50 4 \
    "1" "Conectar a um servidor" \
    "2" "Adicionar novo servidor" \
    "3" "Editar servidor existente" \
    "4" "Remover servidor" \
    "5" "Sair" 2>/tmp/menu_choice

  choice=$(cat /tmp/menu_choice)
  rm -f /tmp/menu_choice

  case $choice in
  1) connect_to_server ;;
  2) add_server ;;
  3) edit_server ;;
  4) remove_server ;;
  5) clear && exit 0 ;;
  *) show_main_menu ;;
  esac
}

# Função para conectar a um servidor
connect_to_server() {
  if [ ! -f "$SERVER_CONFIG" ]; then
    dialog --msgbox "Nenhum servidor configurado ainda." 8 40
    show_main_menu
    return
  fi

  servers=()
  # Filtra linhas vazias e comentários e extrai servidor e descrição
  while IFS= read -r line; do
    if [[ ! -z "$line" && ! "$line" =~ ^# ]]; then
      server_address=$(echo "$line" | cut -d',' -f1)
      server_description=$(echo "$line" | cut -d',' -f2-)
      if [ -z "$server_description" ]; then
        servers+=("$server_address" "Sem descrição")
      else
        servers+=("$server_address" "$server_description")
      fi
    fi
  done <"$SERVER_CONFIG"

  if [ ${#servers[@]} -eq 0 ]; then
    dialog --msgbox "Nenhum servidor válido encontrado no arquivo de configuração." 8 60
    show_main_menu
    return
  fi

  dialog --clear --backtitle "Gerenciador SSH" \
    --title "Conectar a Servidor" \
    --menu "Escolha um servidor para conectar:" 20 60 10 "${servers[@]}" 2>/tmp/server_choice

  selected_server_with_desc=$(cat /tmp/server_choice)
  rm -f /tmp/server_choice

  if [ -n "$selected_server_with_desc" ]; then
    # Extrai apenas o endereço do servidor para a conexão SSH
    selected_server=$(echo "$selected_server_with_desc" | cut -d',' -f1)
    clear
    echo "Conectando a $selected_server..."
    ssh "$selected_server"
    echo "Conexão encerrada. Pressione Enter para continuar..."
    read -r
  fi
  show_main_menu
}

# Função para adicionar um novo servidor
add_server() {
  dialog --clear --backtitle "Gerenciador SSH" \
    --title "Adicionar Novo Servior" \
    --inputbox "Digite o nome de usuário@host ou alias (ex: user@192.168.1.1 ou my_server):" 10 60 2>/tmp/new_server_address

  new_server_address=$(cat /tmp/new_server_address)
  rm -f /tmp/new_server_address

  if [ -n "$new_server_address" ]; then
    dialog --clear --backtitle "Gerenciador SSH" \
      --title "Adicionar Novo Servidor" \
      --inputbox "Digite uma descrição para o servidor (opcional):" 10 60 2>/tmp/new_server_description

    new_server_description=$(cat /tmp/new_server_description)
    rm -f /tmp/new_server_description

    if [ -z "$new_server_description" ]; then
      echo "$new_server_address" >>"$SERVER_CONFIG"
      dialog --msgbox "Servidor \'$new_server_address\' adicionado com sucesso!" 8 40
    else
      echo "$new_server_address,$new_server_description" >>"$SERVER_CONFIG"
      dialog --msgbox "Servidor \'$new_server_address\' com descrição \'$new_server_description\' adicionado com sucesso!" 10 60
    fi
  fi
  show_main_menu
}

# Função para editar um servidor existente
edit_server() {
  if [ ! -f "$SERVER_CONFIG" ]; then
    dialog --msgbox "Nenhum servidor configurado para editar." 8 40
    show_main_menu
    return
  fi

  servers=()
  valid_lines=()
  index=1
  while IFS= read -r line; do
    if [[ ! -z "$line" && ! "$line" =~ ^# ]]; then
      server_address=$(echo "$line" | cut -d',' -f1)
      server_description=$(echo "$line" | cut -d',' -f2-)
      if [ -z "$server_description" ]; then
        servers+=("$index" "$server_address (Sem descrição)")
      else
        servers+=("$index" "$server_address ($server_description)")
      fi
      valid_lines+=("$line")
      ((index++))
    fi
  done <"$SERVER_CONFIG"

  if [ ${#servers[@]} -eq 0 ]; then
    dialog --msgbox "Nenhum servidor válido encontrado para editar." 8 60
    show_main_menu
    return
  fi

  dialog --clear --backtitle "Gerenciador SSH" \
    --title "Editar Servidor" \
    --menu "Escolha o servidor para editar:" 20 60 10 "${servers[@]}" 2>/tmp/edit_choice

  edit_choice=$(cat /tmp/edit_choice)
  rm -f /tmp/edit_choice

  if [ -n "$edit_choice" ]; then
    # Encontra a linha real no arquivo, ignorando comentários e linhas vazias
    line_num=0
    current_valid_index=1
    while IFS= read -r line; do
      ((line_num++))
      if [[ ! -z "$line" && ! "$line" =~ ^# ]]; then
        if [ "$current_valid_index" -eq "$edit_choice" ]; then
          break
        fi
        ((current_valid_index++))
      fi
    done <"$SERVER_CONFIG"

    old_server_entry=$(sed -n "${line_num}p" "$SERVER_CONFIG")
    old_address=$(echo "$old_server_entry" | cut -d',' -f1)
    old_description=$(echo "$old_server_entry" | cut -d',' -f2-)

    dialog --clear --backtitle "Gerenciador SSH" \
      --title "Editar Endereço do Servidor" \
      --inputbox "Editar endereço para \'$old_address\':" 10 60 "$old_address" 2>/tmp/edited_address

    edited_address=$(cat /tmp/edited_address)
    rm -f /tmp/edited_address

    if [ -n "$edited_address" ]; then
      dialog --clear --backtitle "Gerenciador SSH" \
        --title "Editar Descrição do Servidor" \
        --inputbox "Editar descrição para \'$old_description\':" 10 60 "$old_description" 2>/tmp/edited_description

      edited_description=$(cat /tmp/edited_description)
      rm -f /tmp/edited_description

      if [ -z "$edited_description" ]; then
        new_entry="$edited_address"
      else
        new_entry="$edited_address,$edited_description"
      fi
      sed -i "${line_num}s|.*|$new_entry|" "$SERVER_CONFIG"
      dialog --msgbox "Servidor atualizado com sucesso!" 8 40
    fi
  fi
  show_main_menu
}

# Função para remover um servidor
remove_server() {
  if [ ! -f "$SERVER_CONFIG" ]; then
    dialog --msgbox "Nenhum servidor configurado para remover." 8 40
    show_main_menu
    return
  fi

  servers=()
  valid_lines=()
  index=1
  while IFS= read -r line; do
    if [[ ! -z "$line" && ! "$line" =~ ^# ]]; then
      server_address=$(echo "$line" | cut -d',' -f1)
      server_description=$(echo "$line" | cut -d',' -f2-)
      if [ -z "$server_description" ]; then
        servers+=("$index" "$server_address (Sem descrição)")
      else
        servers+=("$index" "$server_address ($server_description)")
      fi
      valid_lines+=("$line")
      ((index++))
    fi
  done <"$SERVER_CONFIG"

  if [ ${#servers[@]} -eq 0 ]; then
    dialog --msgbox "Nenhum servidor válido encontrado para remover." 8 60
    show_main_menu
    return
  fi

  dialog --clear --backtitle "Gerenciador SSH" \
    --title "Remover Servidor" \
    --menu "Escolha o servidor para remover:" 20 60 10 "${servers[@]}" 2>/tmp/remove_choice

  remove_choice=$(cat /tmp/remove_choice)
  rm -f /tmp/remove_choice

  if [ -n "$remove_choice" ]; then
    # Encontra a linha real no arquivo, ignorando comentários e linhas vazias
    line_num=0
    current_valid_index=1
    while IFS= read -r line; do
      ((line_num++))
      if [[ ! -z "$line" && ! "$line" =~ ^# ]]; then
        if [ "$current_valid_index" -eq "$remove_choice" ]; then
          break
        fi
        ((current_valid_index++))
      fi
    done <"$SERVER_CONFIG"

    selected_server_entry=$(sed -n "${line_num}p" "$SERVER_CONFIG")
    dialog --yesno "Tem certeza que deseja remover \'$selected_server_entry\' ?" 8 40
    response=$?
    if [ $response -eq 0 ]; then
      sed -i "${line_num}d" "$SERVER_CONFIG"
      dialog --msgbox "Servidor removido com sucesso!" 8 40
    fi
  fi
  show_main_menu
}

# Início do script
show_main_menu
