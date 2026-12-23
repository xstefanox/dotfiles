#!/usr/bin/env bash

# NOTE argcomplete starts Python on every TAB, so use it for options only
function _ansible_playbook_complete()
{
    if [[ $2 == -* ]]
    then
        if ! declare -F _python_argcomplete > /dev/null
        then
            eval -- "$(register-python-argcomplete ansible-playbook)"
            complete -o bashdefault -o default -F _ansible_playbook_complete ansible-playbook
        fi

        compopt -o nospace
        _python_argcomplete "$@"
    fi
}

if which register-python-argcomplete &> /dev/null
then
    complete -o bashdefault -o default -F _ansible_playbook_complete ansible-playbook
fi
