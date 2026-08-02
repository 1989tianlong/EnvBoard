# Demo .zshrc for EnvBoard screenshots (no real secrets)
export PATH="/usr/local/bin:$PATH"
export PATH="/opt/homebrew/bin:$PATH"
export EDITOR="nvim"
export LANG="en_US.UTF-8"
export NODE_NO_WARNINGS=1

# Tooling
export M2_HOME="$HOME/tools/maven"
export PATH="$M2_HOME/bin:$PATH"

# Commented / disabled
#export OLD_API_ENDPOINT="https://example.com"

# Sensitive-looking keys (fake values for demo only)
export DEMO_API_KEY="sk-demo-not-a-real-key-abcdef"
export DEMO_TOKEN="token_demo_12345"

alias ll='ls -la'
alias gs='git status'

# >>> conda initialize >>>
# !! managed block — do not edit by hand !!
export CONDA_CHANGEPS1=false
# <<< conda initialize <<<

[ -f ~/.fzf.zsh ] && source ~/.fzf.zsh

export PATH="$HOME/bin:$PATH"
