#!/bin/bash

MIC_SOURCE=$(pactl get-default-source 2>/dev/null)

if [[ -z "$MIC_SOURCE" ]]; then
    echo "false"
    exit 0
fi

MIC_STATUS=$(pactl get-source-mute "$MIC_SOURCE" 2>/dev/null | awk '{print $2}')

[[ "$MIC_STATUS" == "yes" ]] && echo "false" || echo "true"
