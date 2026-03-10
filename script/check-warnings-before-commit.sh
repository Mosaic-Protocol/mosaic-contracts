#!/bin/bash

# Script to filter forge build warnings for all modified files
# Usage: ./script/filter-forge-warnings.sh
# Processes all files in src/ that have been modified but not yet committed
# Ignores files in script/ and test/ directories

# Get list of modified files (staged and unstaged) only from src/ directory
MODIFIED_FILES=$(git diff --name-only HEAD | grep -E '^src/.*\.sol$' || true)

if [ -z "$MODIFIED_FILES" ]; then
    echo "No modified .sol files found in src/ directory."
    exit 0
fi

# Convert files list to a format awk can use
# Create pattern: file1:|file2:|file3:
FILE_PATTERN=$(echo "$MODIFIED_FILES" | sed 's|$|:|' | tr '\n' '|' | sed 's/|$//')

# Run forge build and filter warnings/errors for all modified files
# Capture complete error blocks that reference any of the modified files, including:
# - Error/Warning messages (before location)
# - Location lines (--> file:line:col:)
# - Code context lines
forge build 2>&1 | awk -v pattern="$FILE_PATTERN" '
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
    # Match location lines that contain any of our modified file paths
    /-->.*/ {
        # Check if this location line matches our pattern
        if (match($0, pattern)) {
            # Print saved error if we have one
            if (saved_error != "") {
                print saved_error
                saved_error = ""
            }
            # Print location line and start capturing block
            print $0
            in_block = 1
        } else {
            # Not one of our files, reset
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
