# host/jtv specific environment variables
export MYPROC_HOST="myproc.tail95a168.ts.net"
[ -z "$ANDROID_HOME" ] && export ANDROID_HOME=/home/jtv/sys/android/sdk
export PATH=$PATH:$ANDROID_HOME/emulator
export PATH=$PATH:$ANDROID_HOME/platform-tools
export JTV_GITHUB_EMAIL=3536754+jtviegas@users.noreply.github.com

# for pi-web-fetch extension
export PUPPETEER_EXECUTABLE_PATH=/snap/bin/chromium
export CLAUDE_FOLDER="$HOME/.claude"

# azure foundry endpoints
export AZ_FOUNDRY_PRJ001_ENDPOINT=https://tgedr-proj001-resource.services.ai.azure.com/api/projects/tgedr-proj001
export AZ_FOUNDRY_OPENAI_ENDPOINT=https://tgedr-proj001-resource.openai.azure.com/openai/v1

