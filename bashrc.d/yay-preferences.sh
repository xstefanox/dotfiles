#!/bin/bash

function apply-preferences-yay()
{
    if ! command -v yay &> /dev/null
    then
        echo "!!! Error: yay not found, install it first" >&2
        return 1
    fi

    echo ">>> Removing the build dependencies after every AUR build"
    yay -Y --removemake --save
}
