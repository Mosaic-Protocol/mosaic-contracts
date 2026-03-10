#!/bin/bash

# Script to filter forge build warnings for a specific file
# Usage: ./script/filter-forge-warnings.sh <file_path>
# Example: ./script/filter-forge-warnings.sh src/payments-and-rewards/PR_GraduationRangeManager.sol

if [ -z "$1" ]; then
    echo "Usage: $0 <file_path>"
    echo "Example: $0 src/payments-and-rewards/PR_GraduationRangeManager.sol"
    exit 1
fi

FILE_PATH="$1"

# Run forge build and filter warnings/errors for the specified file
# Capture complete error blocks that reference the file, including:
# - Error/Warning messages (before location)
# - Location lines (--> file:line:col:)
# - Code context lines
forge build 2>&1 | awk -v file="$FILE_PATH" '
    BEGIN {
        in_block = 0
        saved_error = ""
    }
    # Save error/warning messages that might precede location
    /^(Error|Warning|warning\[|note\[)/ {
        saved_error = $0
        in_block = 0
        next
    }
    # Match location lines that contain our file path
    /-->.*/ {
        if ($0 ~ file) {
            # Print saved error if we have one
            if (saved_error != "") {
                print saved_error
                saved_error = ""
            }
            # Print location line and start capturing block
            print $0
            in_block = 1
        } else {
            # Not our file, reset
            saved_error = ""
            in_block = 0
        }
        next
    }
    # When in block, print all lines until empty line
    in_block == 1 {
        print $0
        # End block at empty line
        if ($0 == "") {
            in_block = 0
            print ""
        }
        next
    }
    # Clear saved_error if we hit something else
    {
        saved_error = ""
    }
'
