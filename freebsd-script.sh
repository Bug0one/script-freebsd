#!/bin/sh
# ==============================================================================
# Script de Pós-Instalação - FreeBSD
# Compatível com: Máquina Virtual (KVM/QEMU/VirtManager) e Hardware Físico
# Uso: sh freebsd-postinstall.sh  (bash será instalado automaticamente)
# ==============================================================================

# ---------- BOOTSTRAP: garante bash antes de tudo ----------------------------
if [ -z "$BASH_VERSION" ]; then
    echo "[bootstrap] Instalando bash..."
    pkg install -y bash || { echo "Falha ao instalar bash!"; exit 1; }
    echo "[bootstrap] Reiniciando script com bash..."
    exec bash "$0" "$@"
fi

# ---------- LOG ---------------------------------------------------------------
LOGFILE="/var/log/freebsd-postinstall.log"
exec > >(tee -a "$LOGFILE") 2>&1
echo ""
echo "============================================================"
echo "  Início: $(date)"
echo "============================================================"

# ---------- FUNÇÕES UTILITÁRIAS -----------------------------------------------

info()    { echo "\n[INFO]  $1"; }
ok()      { echo "[OK]    $1"; }
erro()    { echo "[ERRO]  $1"; exit 1; }
separador() { echo "\n------------------------------------------------------------"; }

confirmar() {
    # $1 = mensagem de confirmação
    printf "%s [s/N]: " "$1"
    read RESP
    case "$RESP" in
        [sS][iI]|[sS]) return 0 ;;
        *) return 1 ;;
    esac
}

instalar_pkgs() {
    # $@ = lista de pacotes
    info "Instalando: $*"
    pkg install -y "$@" || erro "Falha ao instalar pacotes: $*"
}

# ---------- 1. VERIFICAÇÃO ROOT -----------------------------------------------
separador
info "Verificando privilégios..."
if [ "$(id -u)" -ne 0 ]; then
    erro "Execute este script como root (doas sh $0 ou sudo sh $0)"
fi
ok "Rodando como root."

# ---------- 2. DETECÇÃO DE AMBIENTE (VM ou FÍSICO) ----------------------------
separador
info "Detectando ambiente de execução..."

IS_VM=0
VM_TYPE="desconhecido"

# Verifica via dmidecode / kenv / pciconf
if kenv smbios.bios.vendor 2>/dev/null | grep -qi "QEMU\|Bochs\|SeaBIOS"; then
    IS_VM=1
    VM_TYPE="QEMU/KVM"
elif pciconf -lv 2>/dev/null | grep -qi "VirtIO\|QEMU\|VMware\|VirtualBox"; then
    IS_VM=1
    VM_TYPE="$(pciconf -lv 2>/dev/null | grep -i 'QEMU\|VMware\|VirtualBox' | head -1 | awk -F'[<>]' '{print $2}')"
fi

if [ "$IS_VM" -eq 1 ]; then
    echo "  >> Ambiente detectado: MÁQUINA VIRTUAL ($VM_TYPE)"
else
    echo "  >> Ambiente detectado: HARDWARE FÍSICO"
fi

# ---------- 3. ATUALIZAÇÃO DO SISTEMA -----------------------------------------
separador
info "[1/8] Atualizando repositório e pacotes..."
pkg update       || erro "Falha ao atualizar repositório pkg."
pkg upgrade -y   || erro "Falha ao atualizar pacotes."
ok "Sistema atualizado."

# ---------- 4. USUÁRIO --------------------------------------------------------
separador
info "[2/8] Configuração de usuário..."

while true; do
    printf "  Digite o nome do usuário a configurar: "
    read USERNAME
    [ -z "$USERNAME" ] && echo "  Nome não pode ser vazio. Tente novamente." && continue
    break
done

if ! id "$USERNAME" >/dev/null 2>&1; then
    erro "Usuário '$USERNAME' não encontrado! Crie-o antes de rodar este script."
fi
ok "Usuário '$USERNAME' encontrado."

info "Adicionando '$USERNAME' aos grupos wheel, video e audio..."
pw groupmod wheel -m "$USERNAME" || erro "Falha ao adicionar ao grupo wheel."
pw groupmod video -m "$USERNAME" 2>/dev/null; ok "Grupo video OK (ou não existe, ignorado)."
pw groupmod audio -m "$USERNAME" 2>/dev/null; ok "Grupo audio OK (ou não existe, ignorado)."

# ---------- 5. SUDO -----------------------------------------------------------
separador
info "[3/8] Instalando e configurando sudo..."
instalar_pkgs sudo

SUDOERS="/usr/local/etc/sudoers"
if ! grep -q "^%wheel ALL=(ALL) ALL" "$SUDOERS" 2>/dev/null; then
    # Usa visudo para validar sintaxe antes de salvar
    cp "$SUDOERS" "${SUDOERS}.bak"
    echo "%wheel ALL=(ALL) ALL" >> "$SUDOERS"
    visudo -c -f "$SUDOERS" || {
        echo "  Erro de sintaxe no sudoers! Restaurando backup..."
        cp "${SUDOERS}.bak" "$SUDOERS"
        erro "Configuração do sudoers falhou."
    }
    ok "sudoers configurado."
else
    ok "sudoers já configurado (sem alteração)."
fi

# ---------- 6. PACOTES BASE ---------------------------------------------------
separador
info "[4/8] Instalando pacotes base..."
instalar_pkgs vim bash git htop wget curl neofetch

# bash instalado — avisar que o shebang atual é /bin/sh (compatível POSIX)
ok "Pacotes base instalados."

# ---------- 7. XORG + DBUS ---------------------------------------------------
separador
info "[5/8] Instalando Xorg e D-Bus..."
instalar_pkgs xorg dbus

sysrc dbus_enable=YES
sysrc hald_enable=YES   2>/dev/null || true   # Opcional em versões mais novas
sysrc devd_enable=YES
ok "Xorg e serviços base configurados."

# ---------- 8. AMBIENTE GRÁFICO -----------------------------------------------
separador
echo ""
echo "  ╔══════════════════════════════════════╗"
echo "  ║   Escolha o Ambiente Gráfico         ║"
echo "  ╠══════════════════════════════════════╣"
echo "  ║  1) XFCE      - Leve e rápido        ║"
echo "  ║  2) MATE      - Clássico/Estável      ║"
echo "  ║  3) KDE Plasma- Completo/Moderno      ║"
echo "  ║  4) GNOME     - Pesado/Polido         ║"
echo "  ╚══════════════════════════════════════╝"
printf "  Opção [1-4]: "
read DE_OPTION

case "$DE_OPTION" in
    1)
        info "Instalando XFCE..."
        instalar_pkgs xfce xfce4-goodies lightdm lightdm-gtk-greeter
        sysrc lightdm_enable=YES
        echo "exec startxfce4" > "/home/$USERNAME/.xinitrc"
        DE_NAME="XFCE"
        ;;
    2)
        info "Instalando MATE..."
        instalar_pkgs mate mate-extra lightdm lightdm-gtk-greeter
        sysrc lightdm_enable=YES
        echo "exec mate-session" > "/home/$USERNAME/.xinitrc"
        DE_NAME="MATE"
        ;;
    3)
        info "Instalando KDE Plasma..."
        instalar_pkgs plasma5 sddm
        sysrc sddm_enable=YES
        DE_NAME="KDE Plasma"
        ;;
    4)
        info "Instalando GNOME..."
        instalar_pkgs gnome gdm
        sysrc gdm_enable=YES
        DE_NAME="GNOME"
        ;;
    *)
        erro "Opção inválida: '$DE_OPTION'. Abortando."
        ;;
esac

# Ajusta dono do .xinitrc se foi criado
if [ -f "/home/$USERNAME/.xinitrc" ]; then
    chown "$USERNAME:$USERNAME" "/home/$USERNAME/.xinitrc"
    ok ".xinitrc configurado para $USERNAME."
fi
ok "Ambiente gráfico $DE_NAME instalado."

# ---------- 9. DRIVER GRÁFICO (VM ou FÍSICO) ----------------------------------
separador
info "[6/8] Configuração de driver gráfico..."

if [ "$IS_VM" -eq 1 ]; then
    # --- MÁQUINA VIRTUAL ---
    echo ""
    echo "  Ambiente virtual detectado ($VM_TYPE)."
    echo "  ╔══════════════════════════════════════════════╗"
    echo "  ║   Driver de vídeo para VM                   ║"
    echo "  ╠══════════════════════════════════════════════╣"
    echo "  ║  1) VirtIO GPU (recomendado para KVM)        ║"
    echo "  ║  2) QXL/SPICE  (melhor integração gráfica)   ║"
    echo "  ║  3) VESA/VGA genérico (fallback seguro)      ║"
    echo "  ║  4) Pular (configurar manualmente depois)    ║"
    echo "  ╚══════════════════════════════════════════════╝"
    printf "  Opção [1-4]: "
    read GPU_VM

    case "$GPU_VM" in
        1)
            info "Configurando VirtIO GPU..."
            instalar_pkgs xf86-video-scfb
            # VirtIO no FreeBSD usa scfb ou drm via virtio-gpu
            sysrc kld_list+="virtio_gpu"
            ok "VirtIO GPU configurado."
            ;;
        2)
            info "Configurando QXL/SPICE..."
            instalar_pkgs xf86-video-qxl spice-vdagent
            sysrc spice_vdagentd_enable=YES 2>/dev/null || true
            ok "QXL/SPICE configurado."
            ;;
        3)
            info "Configurando VESA genérico..."
            instalar_pkgs xf86-video-vesa
            ok "VESA configurado."
            ;;
        4)
            ok "Driver de vídeo VM ignorado (configuração manual posterior)."
            ;;
        *)
            echo "  Opção inválida, usando VESA como fallback..."
            instalar_pkgs xf86-video-vesa
            ;;
    esac

else
    # --- HARDWARE FÍSICO ---
    echo ""
    info "Detectando GPU física..."
    GPU_INFO=$(pciconf -lv 2>/dev/null | grep -A4 "vga\|display" | grep "vendor\|device" | head -4)
    echo "$GPU_INFO"

    # Tenta identificar fabricante automaticamente
    GPU_VENDOR=""
    if pciconf -lv 2>/dev/null | grep -qi "Intel Corporation"; then
        GPU_VENDOR="intel"
    elif pciconf -lv 2>/dev/null | grep -qi "Advanced Micro Devices\|AMD\|Radeon"; then
        GPU_VENDOR="amd"
    elif pciconf -lv 2>/dev/null | grep -qi "NVIDIA"; then
        GPU_VENDOR="nvidia"
    fi

    echo ""
    echo "  ╔══════════════════════════════════════════════╗"
    echo "  ║   Driver de vídeo - Hardware Físico         ║"
    echo "  ╠══════════════════════════════════════════════╣"
    echo "  ║  1) Intel          (i915kms)                 ║"
    echo "  ║  2) AMD moderno    (amdgpu)                  ║"
    echo "  ║  3) AMD legado     (radeonkms)               ║"
    echo "  ║  4) NVIDIA         (pkg: nvidia-driver)      ║"
    echo "  ║  5) VESA genérico  (fallback seguro)         ║"
    echo "  ║  6) Pular                                    ║"
    echo "  ╚══════════════════════════════════════════════╝"

    # Sugestão automática
    case "$GPU_VENDOR" in
        intel)  echo "  >> GPU Intel detectada — sugestão: opção 1" ;;
        amd)    echo "  >> GPU AMD detectada  — sugestão: opção 2 ou 3" ;;
        nvidia) echo "  >> GPU NVIDIA detectada — sugestão: opção 4" ;;
        *)      echo "  >> GPU não identificada automaticamente." ;;
    esac

    printf "  Opção [1-6]: "
    read GPU_PHYS

    case "$GPU_PHYS" in
        1)
            info "Instalando driver Intel..."
            instalar_pkgs drm-kmod
            sysrc kld_list+="i915kms"
            ok "Driver Intel configurado."
            ;;
        2)
            info "Instalando driver AMD (amdgpu)..."
            instalar_pkgs drm-kmod
            sysrc kld_list+="amdgpu"
            ok "Driver AMD moderno configurado."
            ;;
        3)
            info "Instalando driver AMD legado (radeonkms)..."
            instalar_pkgs drm-kmod
            sysrc kld_list+="radeonkms"
            ok "Driver AMD legado configurado."
            ;;
        4)
            info "Instalando driver NVIDIA..."
            instalar_pkgs nvidia-driver nvidia-settings nvidia-xconfig
            sysrc kld_list+="nvidia-modeset"
            nvidia-xconfig 2>/dev/null || true
            ok "Driver NVIDIA configurado."
            ;;
        5)
            info "Instalando VESA genérico..."
            instalar_pkgs xf86-video-vesa
            ok "VESA configurado."
            ;;
        6)
            ok "Driver físico ignorado."
            ;;
        *)
            echo "  Opção inválida, pulando driver."
            ;;
    esac
fi

# ---------- 10. SERVIÇOS DO SISTEMA -------------------------------------------
separador
info "[7/8] Ativando serviços essenciais..."

sysrc moused_enable=YES
sysrc powerd_enable=YES

# Serviços adicionais úteis para desktop
sysrc ntpd_enable=YES          # Sincronização de horário
sysrc mixer_enable=YES  2>/dev/null || true
sysrc webcamd_enable=YES 2>/dev/null || true   # Suporte a webcam (USB)

ok "Serviços ativados."

# ---------- 11. FIREFOX (opcional) -------------------------------------------
separador
if confirmar "  Instalar Firefox?"; then
    instalar_pkgs firefox
    ok "Firefox instalado."
else
    ok "Firefox ignorado."
fi

# ---------- 12. LIMPEZA -------------------------------------------------------
separador
info "[8/8] Limpando pacotes orphãos..."
pkg autoremove -y
pkg clean -y
ok "Limpeza concluída."

# ---------- RESUMO FINAL ------------------------------------------------------
separador
echo ""
echo "  ╔══════════════════════════════════════════════════╗"
echo "  ║           INSTALAÇÃO CONCLUÍDA!                 ║"
echo "  ╠══════════════════════════════════════════════════╣"
printf  "  ║  Usuário configurado : %-26s║\n" "$USERNAME"
printf  "  ║  Ambiente gráfico    : %-26s║\n" "$DE_NAME"
printf  "  ║  Ambiente de exec.   : %-26s║\n" "$([ $IS_VM -eq 1 ] && echo "VM ($VM_TYPE)" || echo "Hardware físico")"
echo "  ║  Log salvo em        : /var/log/freebsd-postinstall.log  ║"
echo "  ╠══════════════════════════════════════════════════╣"
echo "  ║  Reinicie com:  reboot                          ║"
echo "  ╚══════════════════════════════════════════════════╝"
echo ""
echo "  Fim: $(date)"
