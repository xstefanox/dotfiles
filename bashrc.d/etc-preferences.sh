#!/bin/bash

#####################
## ETC PREFERENCES ##
#####################

# Apply the system-wide preferences that live under /etc: the work is done by a separate script run as root
function apply-preferences-etc()
{
    sudo "${DOTFILES_PATH}/apply-preferences-etc"
}
