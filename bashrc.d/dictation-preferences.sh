#!/bin/bash

###########################
## DICTATION PREFERENCES ##
###########################

function apply-preferences-dictation()
{
    local config_file="${HOME}/.config/voxtype/config.toml"
    local keybinding_schema='org.cinnamon.desktop.keybindings.custom-keybinding:/org/cinnamon/desktop/keybindings/custom-keybindings/voxtype/'
    local packages=()
    local custom_list
    local model

    if [[ ! -f "${config_file}" ]]
    then
        echo "!!! Error: ${config_file} not found, run install.sh first" >&2
        return 1
    fi

    command -v voxtype &> /dev/null || packages+=(voxtype-bin)
    command -v xdotool &> /dev/null || packages+=(xdotool)
    command -v xclip   &> /dev/null || packages+=(xclip)

    if (( ${#packages[@]} > 0 ))
    then
        echo ">>> Installing the dictation packages: ${packages[*]}"
        add "${packages[@]}" || return 1
    fi

    model=$(sed -n 's/^model *= *"\(.*\)"/\1/p' "${config_file}")
    echo ">>> Downloading the Whisper model ${model} (if missing)"
    voxtype setup --download --model "${model}" --no-post-install || return 1

    if gsettings list-schemas | grep --quiet --line-regexp org.cinnamon.desktop.keybindings
    then
        echo ">>> Binding the Pause key to the dictation toggle"
        gsettings set "${keybinding_schema}" name    'Voxtype dictation'
        gsettings set "${keybinding_schema}" command 'voxtype record toggle'
        gsettings set "${keybinding_schema}" binding "['Pause']"

        custom_list=$(gsettings get org.cinnamon.desktop.keybindings custom-list)

        if [[ "${custom_list}" != *"'voxtype'"* ]]
        then
            if [[ "${custom_list}" == '@as []' || "${custom_list}" == '[]' ]]
            then
                custom_list="['voxtype']"
            else
                custom_list="${custom_list%]}, 'voxtype']"
            fi

            gsettings set org.cinnamon.desktop.keybindings custom-list "${custom_list}"
        fi
    fi

    echo ">>> Enabling the voxtype user service"
    systemctl --user daemon-reload
    systemctl --user enable voxtype
    systemctl --user restart voxtype
}
