#!/bin/bash

########################
## CLAUDE PREFERENCES ##
########################

# Registers the user-scoped MCP servers of Claude Code.
# The Grafana service account tokens are not versioned: they are read from
# GRAFANA_TD_PROD_TOKEN / GRAFANA_TD_DEV_TOKEN if set, otherwise prompted for.
# Leaving a prompt empty keeps the already registered Grafana server untouched.
function apply-preferences-claude-mcp()
{
    local packages=()
    local grafana_prod_token="${GRAFANA_TD_PROD_TOKEN:-}"
    local grafana_dev_token="${GRAFANA_TD_DEV_TOKEN:-}"

    command -v claude &> /dev/null || packages+=(claude-code)
    command -v mcp-grafana &> /dev/null || packages+=(mcp-grafana-bin)

    if (( ${#packages[@]} > 0 ))
    then
        echo ">>> Installing the packages: ${packages[*]}"
        add "${packages[@]}" || return 1
    fi

    if ! command -v gh &> /dev/null
    then
        echo "!!! Error: gh not found, install it first" >&2
        return 1
    fi

    if ! command -v docker &> /dev/null
    then
        echo "!!! Error: docker not found, install it first: the github MCP server runs in a container" >&2
        return 1
    fi

    if ! gh auth status &> /dev/null
    then
        echo "!!! Warning: gh is not authenticated, the github MCP server will not work until you run 'gh auth login'" >&2
    fi

    _claude_mcp_replace()
    {
        local name="$1"
        shift
        claude mcp remove --scope user "${name}" &> /dev/null
        echo ">>> Registering the ${name} MCP server"
        claude mcp add --scope user "${name}" "$@" > /dev/null
    }

    # shellcheck disable=SC2016 # $(gh auth token) must be expanded at server startup, not now
    _claude_mcp_replace github -- sh -c 'GITHUB_PERSONAL_ACCESS_TOKEN=$(gh auth token) exec docker run -i --rm -e GITHUB_PERSONAL_ACCESS_TOKEN ghcr.io/github/github-mcp-server'
    if command -v mcp-server-fetch &> /dev/null
    then
        _claude_mcp_replace fetch -- mcp-server-fetch --no-readability-js
    else
        echo "!!! Warning: mcp-server-fetch not found, install it manually (e.g. 'pipx install mcp-server-fetch') and run this function again: skipping the fetch MCP server" >&2
    fi
    _claude_mcp_replace context7 --transport http https://mcp.context7.com/mcp

    if [[ -z "${grafana_prod_token}" ]]
    then
        read -r -s -p "Grafana PROD service account token (empty to skip): " grafana_prod_token
        echo
    fi

    if [[ -n "${grafana_prod_token}" ]]
    then
        _claude_mcp_replace grafana-td-prod \
            --env GRAFANA_URL=https://grafana.deliverability.email \
            --env GRAFANA_SERVICE_ACCOUNT_TOKEN="${grafana_prod_token}" \
            -- mcp-grafana --disable-write --usage-stats disabled
    else
        echo ">>> Skipping the grafana-td-prod MCP server"
    fi

    if [[ -z "${grafana_dev_token}" ]]
    then
        read -r -s -p "Grafana DEV service account token (empty to skip): " grafana_dev_token
        echo
    fi

    if [[ -n "${grafana_dev_token}" ]]
    then
        _claude_mcp_replace grafana-td-dev \
            --env GRAFANA_URL=https://grafana.deliverability.dev \
            --env GRAFANA_SERVICE_ACCOUNT_TOKEN="${grafana_dev_token}" \
            -- mcp-grafana --usage-stats disabled
    else
        echo ">>> Skipping the grafana-td-dev MCP server"
    fi

    unset -f _claude_mcp_replace
}
