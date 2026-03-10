#!/usr/bin/env python3
"""
Script to plot price progression over purchases from CSV data.
"""

import pandas as pd
import matplotlib.pyplot as plt
import sys
import os

def plot_progression(csv_path):
    """
    Plot price progression over purchases.
    
    Args:
        csv_path: Path to the CSV file containing progression data
    """
    # Read the CSV file
    try:
        df = pd.read_csv(csv_path)
    except FileNotFoundError:
        print(f"Error: File '{csv_path}' not found.")
        sys.exit(1)
    except Exception as e:
        print(f"Error reading CSV file: {e}")
        sys.exit(1)
    
    # Extract the required columns
    purchase_col = "Swap Number"
    price_col = "Price (1 collateral -> curve)"
    
    # Check if columns exist
    if purchase_col not in df.columns:
        print(f"Error: Column '{purchase_col}' not found in CSV.")
        print(f"Available columns: {', '.join(df.columns)}")
        sys.exit(1)
    
    if price_col not in df.columns:
        print(f"Error: Column '{price_col}' not found in CSV.")
        print(f"Available columns: {', '.join(df.columns)}")
        sys.exit(1)
    
    # Extract data and convert to numeric
    purchases = pd.to_numeric(df[purchase_col], errors='coerce')
    prices = pd.to_numeric(df[price_col], errors='coerce')
    
    # Create the plot
    plt.figure(figsize=(12, 6))
    plt.plot(purchases, prices, linewidth=1.5, color='#2E86AB')
    plt.xlabel('Purchase', fontsize=12)
    plt.ylabel('Price', fontsize=12)
    plt.title('Price Progression Over Purchases', fontsize=14, fontweight='bold')
    plt.grid(True, alpha=0.3)
    plt.tight_layout()
    
    # Show the plot
    plt.show()

if __name__ == "__main__":
    # Default CSV path
    default_csv = "simulation/actual/progression_actual.csv"
    
    # Use command line argument if provided, otherwise use default
    csv_path = sys.argv[1] if len(sys.argv) > 1 else default_csv
    
    # Convert to absolute path if relative
    if not os.path.isabs(csv_path):
        script_dir = os.path.dirname(os.path.abspath(__file__))
        # If script is in simulation/, go up one level to project root
        if os.path.basename(script_dir) == "simulation":
            project_root = os.path.dirname(script_dir)
        else:
            project_root = script_dir
        csv_path = os.path.join(project_root, csv_path)
    
    plot_progression(csv_path)

