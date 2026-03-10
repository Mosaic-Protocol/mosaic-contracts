#!/usr/bin/env python3
"""
Script to extract unique slug ranges from all change CSV files.
Processes all files in simulation/actual/changes, extracts "ahead" slugs,
and saves unique range combinations with their token amounts.
"""

import pandas as pd
import sys
import os
import glob
from pathlib import Path

def process_changes_files(changes_dir, output_file):
    """
    Process all CSV files in changes directory and extract unique slug ranges.
    
    Args:
        changes_dir: Path to the directory containing change CSV files
        output_file: Path to the output CSV file
    """
    # Dictionary to store unique range combinations
    # Key: (Range lower, Range upper) tuple
    # Value: (Token0Amount, Token1Amount) tuple
    unique_ranges = {}
    
    # Get all CSV files in the directory and sort them by name
    csv_files = sorted(glob.glob(os.path.join(changes_dir, "*.csv")))
    
    if not csv_files:
        print(f"Warning: No CSV files found in '{changes_dir}'")
        return
    
    print(f"Found {len(csv_files)} CSV files to process")
    
    # Process each file in order
    for csv_file in csv_files:
        print(f"Processing: {os.path.basename(csv_file)}")
        
        try:
            # Read the CSV file, skipping comment lines
            df = pd.read_csv(csv_file, comment='#')
        except Exception as e:
            print(f"Error reading '{csv_file}': {e}")
            continue
        
        # Check if required columns exist
        required_cols = ["Slug ID", "Range lower", "Range upper", "Token0Amount", "Token1Amount"]
        missing_cols = [col for col in required_cols if col not in df.columns]
        if missing_cols:
            print(f"Warning: Missing columns in '{csv_file}': {', '.join(missing_cols)}")
            continue
        
        # Filter rows where Slug ID starts with "ahead"
        ahead_rows = df[df["Slug ID"].astype(str).str.startswith("ahead")]
        
        # Process each ahead row
        for _, row in ahead_rows.iterrows():
            range_lower = row["Range lower"]
            range_upper = row["Range upper"]
            token0_amount = row["Token0Amount"]
            token1_amount = row["Token1Amount"]
            
            # Create a key from the range
            range_key = (range_lower, range_upper)
            
            # If this range combination hasn't been seen yet, save it
            if range_key not in unique_ranges:
                unique_ranges[range_key] = (token0_amount, token1_amount)
    
    # Create a DataFrame from the collected data
    if not unique_ranges:
        print("No unique ranges found")
        return
    
    # Prepare data for DataFrame
    data = []
    for (range_lower, range_upper), (token0_amount, token1_amount) in sorted(unique_ranges.items()):
        data.append({
            "Range lower": range_lower,
            "Range upper": range_upper,
            "Token0Amount": token0_amount,
            "Token1Amount": token1_amount
        })
    
    # Create DataFrame
    summary_df = pd.DataFrame(data)
    
    # Sort by absolute value of Range lower (closest to zero first)
    # For same absolute value, negative values come before positive
    summary_df['_abs_range_lower'] = summary_df['Range lower'].abs()
    summary_df = summary_df.sort_values(by=['_abs_range_lower', 'Range lower', 'Range upper'])
    summary_df = summary_df.drop(columns=['_abs_range_lower'])
    
    # Save to output file
    summary_df.to_csv(output_file, index=False)
    print(f"\nSummary saved to: {output_file}")
    print(f"Total unique ranges: {len(summary_df)}")

if __name__ == "__main__":
    # Get script directory
    script_dir = os.path.dirname(os.path.abspath(__file__))
    
    # Determine project root (if script is in simulation/, go up one level)
    if os.path.basename(script_dir) == "simulation":
        project_root = os.path.dirname(script_dir)
    else:
        project_root = script_dir
    
    # Default paths
    default_changes_dir = os.path.join(project_root, "simulation", "actual", "changes")
    default_output_file = os.path.join(project_root, "simulation", "actual", "slug_summary.csv")
    
    # Use command line arguments if provided
    changes_dir = sys.argv[1] if len(sys.argv) > 1 else default_changes_dir
    output_file = sys.argv[2] if len(sys.argv) > 2 else default_output_file
    
    # Convert to absolute paths if relative
    if not os.path.isabs(changes_dir):
        changes_dir = os.path.join(project_root, changes_dir)
    if not os.path.isabs(output_file):
        output_file = os.path.join(project_root, output_file)
    
    # Create output directory if it doesn't exist
    os.makedirs(os.path.dirname(output_file), exist_ok=True)
    
    process_changes_files(changes_dir, output_file)
