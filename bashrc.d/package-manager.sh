#!/bin/bash

########################
## PACKAGE MANAGEMENT ##
########################

function _package_manager_as_root()
{
    if [[ $UID == 0 ]]
    then
        "$@"
    else
        sudo "$@"
    fi
}

## dpkg-based distros package manager functions
if which dpkg &> /dev/null
then
    if which nala &> /dev/null
    then
        function add()          { sudo nala install "$@"; }
        function purge()        { sudo nala purge "$@"; }
        function dist-upgrade() { sudo nala upgrade "$@"; }
        function dist-sync()    { sudo nala update "$@"; }
        function show()         { nala show "$@"; }

        function search()
        {
            nala list "$@"
        }
    else
        function add()          { _package_manager_as_root apt-get install "$@"; }
        function purge()        { _package_manager_as_root apt-get autoremove "$@"; }
        function dist-upgrade() { _package_manager_as_root apt-get dist-upgrade "$@"; }
        function dist-sync()    { _package_manager_as_root apt-get update "$@"; }
        function show()         { apt-cache show "$@"; }

        function search()
        {
            apt-cache search --names-only "$@" | sort
        }
    fi

    function list() { dpkg -L "$@"; }

    function apt-list-from-repository()
    {
        eval "aptitude search '~S ~i (~O"$1")'"
    }

## rpm-based distros using yum package manager functions
elif which yum &> /dev/null
then
    function add()          { _package_manager_as_root yum install "$@"; }
    function purge()        { _package_manager_as_root yum erase "$@"; }
    function dist-upgrade() { _package_manager_as_root yum upgrade "$@"; }
    function dist-sync()    { yum check-update "$@"; }
    function search()       { yum search "$@"; }
    function show()         { yum info "$@"; }
    function list()         { repoquery --list "$@"; }

## Arch-based distros using yay package manager functions
elif which yay &> /dev/null
then
    function add()          { yay -S "$@"; }
    function purge()        { yay -Rns "$@"; }
    function dist-upgrade() { yay -Syu "$@"; }
    function search()       { yay -Ss "$@"; }
    function show()         { yay -Si "$@"; }
    function list()         { yay -Ql "$@"; }

## Cygwin
elif [[ $OSTYPE == cygwin ]] && which apt-cyg &> /dev/null
then
    function add()          { apt-cyg install "$@"; }
    function purge()        { apt-cyg remove "$@"; }
    function dist-upgrade() { echo "Not implemented!"; false; }
    function dist-sync()    { apt-cyg update "$@"; }
    function search()       { apt-cyg search "$@"; }
    function show()         { apt-cyg show "$@"; }
    function list()         { apt-cyg listfiles "$@"; }
fi
