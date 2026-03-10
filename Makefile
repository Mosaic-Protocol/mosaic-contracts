# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
#                          Mosaic Makefile
#
# WARNING: This file is part of the git repo. DO NOT INCLUDE SENSITIVE DATA!
#
# The Mosaic smart contracts project uses this Makefile to execute 
# common tasks.
#
# The Makefile supports a help command, i.e. `make help`.
#
# Expected enviroment variables are defined in the `.env` file.
#
# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

# This loads in the environment file (defaults to .env)
ENV_FILE ?= .env

ifneq (,$(wildcard ./$(ENV_FILE)))
    include $(ENV_FILE)
    export
endif

# -----------------------------------------------------------------------------
# Common
.PHONY: check-foundry-version
check-foundry-version: # Check if Foundry version matches requirements (1.4.4)
	@echo "Checking Foundry version..."
	@REQUIRED_VERSION="1.4.4"; \
	CURRENT_VERSION=$$(forge --version 2>/dev/null | grep -oP 'Version: \K[0-9]+\.[0-9]+\.[0-9]+' || echo "unknown"); \
	if [ "$$CURRENT_VERSION" = "unknown" ]; then \
		echo "Error: Foundry is not installed or not in PATH"; \
		exit 1; \
	fi; \
	if [ "$$CURRENT_VERSION" != "$$REQUIRED_VERSION" ]; then \
		echo "Error: Foundry version mismatch!"; \
		echo "  Required: $$REQUIRED_VERSION"; \
		echo "  Current:  $$CURRENT_VERSION"; \
		echo ""; \
		echo "To install the correct version, run:"; \
		echo "  foundryup -i $$REQUIRED_VERSION"; \
		exit 1; \
	else \
		echo "✓ Foundry version $$CURRENT_VERSION is correct"; \
	fi

.PHONY: clean
clean: # Remove build artifacts
	@forge clean

.PHONY: install
install: # Installs the required dependencies
	@forge install

.PHONY: build
build: check-foundry-version # Build project
	@forge build

.PHONY: list-size
list-size: # Print the size of contracts
	@{ \
	trap 'mv .test/ test/; mv .script/ script/; mv .templates/ src/templates/' EXIT; \
	mv test/ .test/; \
	mv script/ .script/; \
	mv src/templates/ .templates/; \
	forge build --sizes; \
	}

.PHONY: check-size
check-size: # Checks the size of contracts
	@{ \
	trap 'mv .test/ test/; mv .script/ script/; mv .templates/ src/templates/' EXIT; \
	mv test/ .test/; \
	mv script/ .script/; \
	mv src/templates/ .templates/; \
	forge build --sizes | awk '!/----/ && /-[0-9]+/ { print; FOUND=1} END { if (!FOUND) { print "All contracts within the limit."; exit 0 }; if (FOUND) { exit 1 } }'; \
	}

.PHONY: update
update: # Update dependencies
	@forge update

.PHONY: test
test: check-foundry-version # Run whole test suite
	@forge test -vvv

.PHONY: testFuzz
testFuzz: # Run whole test suite with a custom amount of fuzz runs
	@if [ "$(filter-out $@,$(MAKECMDGOALS))" -ge 1 ] 2>/dev/null; then \
		export FOUNDRY_FUZZ_RUNS=$(filter-out $@,$(MAKECMDGOALS)); \
	else \
		read -p "Fuzz runs (no input = defaults to 1024): " RUNS; \
		export FOUNDRY_FUZZ_RUNS=$$(if [ "$$RUNS" -ge 1 ] 2>/dev/null; then echo $$RUNS; else echo 1024; fi); \
	fi; \
	if [ $$FOUNDRY_FUZZ_RUNS -gt 1024 ]; then \
		export FOUNDRY_FUZZ_MAX_TEST_REJECTS=$$((FOUNDRY_FUZZ_RUNS * 50)); \
	else \
		export FOUNDRY_FUZZ_MAX_TEST_REJECTS=65536; \
	fi; \
	echo "Running tests with $${FOUNDRY_FUZZ_RUNS} fuzz runs and $${FOUNDRY_FUZZ_MAX_TEST_REJECTS} accepted test rejections..."; \
	forge test -vvv

# -----------------------------------------------------------------------------
# Individual Component Tests

.PHONY: testAccessAndGovernance
testAccessAndGovernance: # Run access-and-governance unit tests
	@make pre-test
	@forge test -vvv --match-path "*/unit/access-and-governance/*"

.PHONY: testAdapter
testAdapter: # Run adapter unit tests
	@make pre-test
	@forge test -vvv --match-path "*/unit/adapter/*"

.PHONY: testBase
testBase: # Run base unit tests
	@make pre-test
	@forge test -vvv --match-path "*/unit/base/*"

.PHONY: testCoreProtocol
testCoreProtocol: # Run core-protocol unit tests
	@make pre-test
	@forge test -vvv --match-path "*/unit/core-protocol/*"

.PHONY: testLibrary
testLibrary: # Run library unit tests
	@make pre-test
	@forge test -vvv --match-path "*/unit/library/*"

.PHONY: testPaymentsAndRewards
testPaymentsAndRewards: # Run payments-and-rewards unit tests
	@make pre-test
	@forge test -vvv --match-path "*/unit/payments-and-rewards/*"

.PHONY: testToken
testToken: # Run token unit tests
	@make pre-test
	@forge test -vvv --match-path "*/unit/token/*"

.PHONY: testVaultManagement
testVaultManagement: # Run vault-management unit tests
	@make pre-test
	@forge test -vvv --match-path "*/unit/vault-management/*"

.PHONY: testWorkflowFactory
testWorkflowFactory: # Run workflow-factory unit tests
	@make pre-test
	@forge test -vvv --match-path "*/unit/workflow-factory/*"

.PHONY: testE2e
testE2e: # Run e2e test suite
	@make pre-test
	@forge test -vvv --match-path "*/e2e/*"

.PHONY: testScripts
testScripts: # Run deployment script verification
	@echo "### Run scripts"

	@echo "Run DeploymentScript"
	@forge script script/deploymentScript/DeploymentScript.s.sol:DeploymentScript


# -----------------------------------------------------------------------------
# Static Analyzers

.PHONY: analyze-slither
analyze-slither: # Run slither analyzer against project (requires solc-select)
	@forge build --extra-output abi --extra-output userdoc --extra-output devdoc --extra-output evm.methodIdentifiers
	@solc-select use 0.8.23
	@slither --ignore-compile src/common      || \
	slither --ignore-compile src/external     || \
	slither --ignore-compile src/factories    || \
	slither --ignore-compile src/modules      || \
	slither --ignore-compile src/orchestrator || \
	slither --ignore-compile src/proxies

.PHONY: analyze-c4udit
analyze-c4udit: # Run c4udit analyzer against project
	@c4udit src

# -----------------------------------------------------------------------------
# Reports

.PHONY: report-gas
report-gas: # Print gas report
	@forge test --gas-report

.PHONY: report-cov
report-cov: # Print coverage report
	@echo "### Running tests & generating the coverage report..."
	@forge coverage --report lcov
	@genhtml lcov.info --branch-coverage --output-dir coverage
	@forge snapshot

# -----------------------------------------------------------------------------
# Formatting

.PHONY: fmt
fmt: # Format code
	@forge fmt

.PHONY: fmt-check
fmt-check: # Check whether code formatted correctly
	@forge fmt --check

# -----------------------------------------------------------------------------
# Git

pre-test: # format and export correct data
	@echo "### Formatting..."
	@forge fmt

	@echo "### Env variables to make sure the local tests runs"
	@echo "### equally long compared to the CI tests"
	@export FOUNDRY_FUZZ_RUNS=1024
	@export FOUNDRY_FUZZ_MAX_TEST_REJECTS=65536

.PHONY: pre-commit
pre-commit: # Git pre-commit hook
	@echo "### Checking the contract size"
	@make check-size
	
	@echo "### Running the scripts"
	@make testScripts

	@echo "### Configure tests"
	@make pre-test

	@echo "### Running the tests"
	@forge test

# -----------------------------------------------------------------------------
# Local Development

.PHONY: chain
chain: # Start local Anvil network
	@rm -f deployedAddresses/local.json
	@echo "Starting local Anvil network on port $$ANVIL_PORT..."
	@anvil --port $$ANVIL_PORT --accounts 10 --balance 10000 --auto-impersonate

.PHONY: chain-fork
chain-fork: # Start local Anvil network
	@rm -f deployedAddresses/local.json
	@echo "Forking $$FORK_URL..."
	@echo "Starting local Anvil network on port $$ANVIL_PORT..."
	@anvil --port $$ANVIL_PORT --accounts 10 --balance 10000 --auto-impersonate --fork-url $$FORK_URL

.PHONY: deploy
deploy: # Deploy to local network (requires Anvil running)
	@echo "Deploying Mosaic protocol..."
	@if [ -z "$$RPC_URL" ]; then \
		echo "Error: RPC_URL not set. Run 'source .env' first."; \
		exit 1; \
	fi
	@forge script script/deploymentScript/DeploymentScript.s.sol \
		--rpc-url $$RPC_URL \
		--account $$DEPLOYER_ACCOUNT \
		--broadcast \
		--slow

.PHONY: launchpadFactoryDeploy
launchpadFactoryDeploy: # Deploy Launchpad Factory Workflow
	@echo "Deploying Launchpad Factory Workflow..."
	@if [ -z "$$RPC_URL" ]; then \
		echo "Error: RPC_URL not set. Set it in .env or as environment variable."; \
		exit 1; \
	fi
	@echo "Note: Contract addresses will be read automatically from deployedAddresses.json"
	@echo "Note: Using testUser1's private key for real transactions"
	@forge script script/launchpad/LaunchpadFactoryDeploy.s.sol \
		--rpc-url $$RPC_URL \
		--account $$DEPLOYER_ACCOUNT \
		--broadcast
	@echo "Launchpad Factory Workflow deployment completed! Check broadcast/ directory for details."


.PHONY: launchpadFactoryRequireStakingDeploy
launchpadFactoryRequireStakingDeploy: # Deploy Launchpad Factory Workflow
	@echo "Deploying Launchpad Factory Require Staking Workflow..."
	@if [ -z "$$RPC_URL" ]; then \
		echo "Error: RPC_URL not set. Set it in .env or as environment variable."; \
		exit 1; \
	fi
	@echo "Note: Contract addresses will be read automatically from deployedAddresses.json"
	@echo "Note: Using testUser1's private key for real transactions"
	@forge script script/launchpad/LaunchpadFactoryRequireStakingDeploy.s.sol \
		--rpc-url $$RPC_URL \
		--account $$DEPLOYER_ACCOUNT \
		--broadcast
	@echo "Launchpad Factory Require Staking Workflow deployment completed! Check broadcast/ directory for details."

.PHONY: createBc
createBc: # Create a Bonding Curve with Launchpad Factory
	@echo "Creating a Bonding Curve with Launchpad Factory..."
	@if [ -z "$$RPC_URL" ]; then \
		echo "Error: RPC_URL not set. Set it in .env or as environment variable."; \
		exit 1; \
	fi
	@echo "Note: Contract addresses will be read automatically from deployedAddresses.json"
	@echo "Note: Using testUser1's and testUser2's private key for real transactions"
	@forge script script/launchpad/CreateBc.s.sol:CreateBc \
		--rpc-url $$RPC_URL \
		--account $$DEPLOYER_ACCOUNT \
		--broadcast
	@echo "Workflow deployment part 2 completed! Check broadcast/ directory for details."

.PHONY: createBcRequireFactory
createBcRequireFactory: # Create a Bonding Curve with Launchpad Factory
	@echo "Creating a Bonding Curve with Launchpad Factory Require Factory..."
	@if [ -z "$$RPC_URL" ]; then \
		echo "Error: RPC_URL not set. Set it in .env or as environment variable."; \
		exit 1; \
	fi
	@echo "Note: Contract addresses will be read automatically from deployedAddresses.json"
	@echo "Note: Using testUser1's and testUser2's private key for real transactions"
	@forge script script/launchpad/CreateBcRequireFactory.s.sol:CreateBcRequireFactory \
		--rpc-url $$RPC_URL \
		--account $$DEPLOYER_ACCOUNT \
		--broadcast
	@echo "Workflow deployment with Require Factory completed! Check broadcast/ directory for details."

.PHONY: simpleTransferLS
simpleTransferLS: # Execute a Simple Transfer Launchpad Strategy
	@echo "Executing a Simple Transfer Launchpad Strategy..."
	@echo "Note: Contract addresses will be read automatically from deployedAddresses.json"
	@echo "Note: Using testUser1's private key for real transactions"
	@forge script script/launchpad/strategies/SimpleTransferLS.s.sol:SimpleTransferLS \
		--rpc-url $$RPC_URL \
		--account $$DEPLOYER_ACCOUNT \
		--broadcast
	@echo "Simple Transfer Launchpad Strategy execution completed! Check broadcast/ directory for details."

.PHONY: buyAndSellOnBc
buyAndSellOnBc: # Buy and sell on a Bonding Curve
	@echo "Buying and selling on a Bonding Curve..."
	@echo "Note: Contract addresses will be read automatically from deployedAddresses.json"
	@echo "Note: Using testUser1's private key for real transactions"
	@forge script script/launchpad/BuyAndSellOnBc.s.sol:BuyAndSellOnBc \
		--rpc-url $$RPC_URL \
		--account $$DEPLOYER_ACCOUNT \
		--broadcast
	@echo "Buy and sell on a Bonding Curve completed! Check broadcast/ directory for details."

.PHONY: mintTokens
mintTokens: # Mint tokens
	@echo "Minting tokens..."
	@if [ -z "$$RPC_URL" ]; then \
		echo "Error: RPC_URL not set. Set it in .env or as environment variable."; \
		exit 1; \
	fi
	@echo "Note: Using testUser1's private key for real transactions"
	@forge script script/launchpad/MintTokens.s.sol \
		--rpc-url $$RPC_URL \
		--account $$DEPLOYER_ACCOUNT \
		--broadcast
	@echo "Minting tokens completed! Check broadcast/ directory for details."


.PHONY: fetchLaunchpadAddresses
fetchLaunchpadAddresses: # Execute a Swap Launchpad Strategy
	@forge script script/launchpad/FetchLaunchpadAddresses.s.sol:FetchLaunchpadAddresses --rpc-url $$RPC_URL


.PHONY: deployHookClmmFactory
deployHookClmmFactory: # Deploy Hook CLMM Factory workflow (required before deployUniswapV4Hook)
	@echo "Deploying Hook CLMM Factory workflow..."
	@if [ -z "$$RPC_URL" ]; then \
		echo "Error: RPC_URL not set. Set it in .env or as environment variable."; \
		exit 1; \
	fi
	@forge script script/uniswapv4hook/DeployHookClmmFactory.s.sol:DeployHookClmmFactory \
		--rpc-url $$RPC_URL \
		--account $$DEPLOYER_ACCOUNT \
		--broadcast \
		--slow

.PHONY: deployUniswapV4Hook
deployUniswapV4Hook: # Deploy UniswapV4 Hook workflow (requires deployHookClmmFactory first)
	@echo "Deploying UniswapV4 Hook (Pure Deployment)..."
	@if [ -z "$$RPC_URL" ]; then \
		echo "Error: RPC_URL not set. Set it in .env or as environment variable."; \
		exit 1; \
	fi
	@forge script script/uniswapv4hook/DeployUniswapV4Hook.s.sol:DeployUniswapV4Hook \
		--rpc-url $$RPC_URL \
		--account $$DEPLOYER_ACCOUNT \
		--broadcast \
		--slow

.PHONY: simulatePoolProgression
simulatePoolProgression: # Simulate pool progression and generate CSV files for comparison
	@echo "Simulating Pool Progression..."
	@if [ -z "$$RPC_URL" ]; then \
		echo "Error: RPC_URL not set. Set it in .env or as environment variable."; \
		exit 1; \
	fi
	@forge script script/uniswapv4hook/SimulatePoolProgression.s.sol:SimulatePoolProgression \
		--rpc-url $$RPC_URL \
		--account $$DEPLOYER_ACCOUNT \
		--gas-limit 18446744073709551615 \
		--broadcast \
		--slow

.PHONY: simulatePoolProgressionFull
simulatePoolProgressionFull: # Full simulation workflow: start chain, deploy, and simulate pool progression
	@echo "=========================================="
	@echo "Full Pool Progression Simulation Workflow"
	@echo "=========================================="
	@echo ""
	@if [ -z "$$RPC_URL" ]; then \
		echo "Error: RPC_URL not set. Run 'source .env' first."; \
		exit 1; \
	fi
	@echo "Step 1/5: Starting Anvil chain in background..."
	@rm -f deployedAddresses/local.json
	@rm -f /tmp/anvil_pid.txt 2>/dev/null || true
	@anvil --port $$ANVIL_PORT --accounts 10 --balance 1000 --auto-impersonate --fork-url https://reth-ethereum.ithaca.xyz/rpc > /tmp/anvil.log 2>&1 & \
		echo $$! > /tmp/anvil_pid.txt
	@echo "  Anvil started (PID: $$(cat /tmp/anvil_pid.txt))"
	@echo "  Waiting for chain to be ready..."
	@sleep 5
	@echo "  Chain should be ready now"
	@echo ""
	@echo "Step 2/5: Deploying Mosaic protocol..."
	@make deploy || (echo "Deployment failed. Stopping Anvil..."; kill $$(cat /tmp/anvil_pid.txt 2>/dev/null) 2>/dev/null || true; rm -f /tmp/anvil_pid.txt; exit 1)
	@echo ""
	@echo "Step 3/5: Deploying Hook CLMM Factory workflow..."
	@make deployHookClmmFactory || (echo "Factory deployment failed. Stopping Anvil..."; kill $$(cat /tmp/anvil_pid.txt 2>/dev/null) 2>/dev/null || true; rm -f /tmp/anvil_pid.txt; exit 1)
	@echo ""
	@echo "Step 4/5: Deploying UniswapV4 Hook workflow..."
	@make deployUniswapV4Hook || (echo "Hook deployment failed. Stopping Anvil..."; kill $$(cat /tmp/anvil_pid.txt 2>/dev/null) 2>/dev/null || true; rm -f /tmp/anvil_pid.txt; exit 1)
	@echo ""
	@echo "Step 5/5: Running pool progression simulation..."
	@make simulatePoolProgression || (echo "Simulation failed. Stopping Anvil..."; kill $$(cat /tmp/anvil_pid.txt 2>/dev/null) 2>/dev/null || true; rm -f /tmp/anvil_pid.txt; exit 1)
	@echo ""
	@echo "=========================================="
	@echo "Workflow completed successfully!"
	@echo "=========================================="
	@echo "Stopping Anvil chain..."
	@kill $$(cat /tmp/anvil_pid.txt 2>/dev/null) 2>/dev/null || true
	@rm -f /tmp/anvil_pid.txt
	@echo "Anvil stopped."
	@echo ""
	@echo "Results:"
	@echo "  - Progression data: simulation/actual/progression_actual.csv"
	@echo "  - Change snapshots: simulation/actual/changes/"

.PHONY: simulateFewPurchases
simulateFewPurchases:
	@echo "Simulating Few Purchases..."
	@if [ -z "$$RPC_URL" ]; then \
		echo "Error: RPC_URL not set. Set it in .env or as environment variable."; \
		exit 1; \
	fi
	@forge script script/uniswapv4hook/SimulateFewPurchases.s.sol:SimulateFewPurchases \
		--rpc-url $$RPC_URL \
		--account $$DEPLOYER_ACCOUNT \
		--gas-limit 18446744073709551615 \
		--broadcast \
		--slow

.PHONY: simulateFewPurchasesFull
simulateFewPurchasesFull: # Full simulation workflow: start chain, deploy, and simulate few purchases
	@echo "=========================================="
	@echo "Full Few Purchases Simulation Workflow"
	@echo "=========================================="
	@echo ""
	@if [ -z "$$RPC_URL" ]; then \
		echo "Error: RPC_URL not set. Run 'source .env' first."; \
		exit 1; \
	fi
	@echo "Step 1/5: Starting Anvil chain in background..."
	@rm -f deployedAddresses/local.json
	@rm -f /tmp/anvil_pid.txt 2>/dev/null || true
	@anvil --port $$ANVIL_PORT --accounts 10 --balance 1000 --auto-impersonate --fork-url https://reth-ethereum.ithaca.xyz/rpc > /tmp/anvil.log 2>&1 & \
		echo $$! > /tmp/anvil_pid.txt
	@echo "  Anvil started (PID: $$(cat /tmp/anvil_pid.txt))"
	@echo "  Waiting for chain to be ready..."
	@sleep 5
	@echo "  Chain should be ready now"
	@echo ""
	@echo "Step 2/5: Deploying Mosaic protocol..."
	@make deploy || (echo "Deployment failed. Stopping Anvil..."; kill $$(cat /tmp/anvil_pid.txt 2>/dev/null) 2>/dev/null || true; rm -f /tmp/anvil_pid.txt; exit 1)
	@echo ""
	@echo "Step 3/5: Deploying Hook CLMM Factory workflow..."
	@make deployHookClmmFactory || (echo "Factory deployment failed. Stopping Anvil..."; kill $$(cat /tmp/anvil_pid.txt 2>/dev/null) 2>/dev/null || true; rm -f /tmp/anvil_pid.txt; exit 1)
	@echo ""
	@echo "Step 4/5: Deploying UniswapV4 Hook workflow..."
	@make deployUniswapV4Hook || (echo "Hook deployment failed. Stopping Anvil..."; kill $$(cat /tmp/anvil_pid.txt 2>/dev/null) 2>/dev/null || true; rm -f /tmp/anvil_pid.txt; exit 1)
	@echo ""
	@echo "Step 5/5: Running pool progression simulation..."
	@make simulateFewPurchases || (echo "Simulation failed. Stopping Anvil..."; kill $$(cat /tmp/anvil_pid.txt 2>/dev/null) 2>/dev/null || true; rm -f /tmp/anvil_pid.txt; exit 1)
	@echo ""
	@echo "=========================================="
	@echo "Workflow completed successfully!"
	@echo "=========================================="
	@echo "Stopping Anvil chain..."
	@kill $$(cat /tmp/anvil_pid.txt 2>/dev/null) 2>/dev/null || true
	@rm -f /tmp/anvil_pid.txt
	@echo "Anvil stopped."
	@echo ""
	@echo "Results:"
	@echo "  - Progression data: simulation/actual/progression_actual.csv"
	@echo "  - Change snapshots: simulation/actual/changes/"

.PHONY: uniV4InitialSeed
uniV4InitialSeed:
	@forge script script/uniswapv4hook/InitialSeed.s.sol:InitialSeed \
		--rpc-url $$RPC_URL \
		--account $$DEPLOYER_ACCOUNT \
		--broadcast

.PHONY: uniV4BuyMany
uniV4BuyMany:
	@forge script script/uniswapv4hook/BuyMany.s.sol:BuyMany \
		--rpc-url $$RPC_URL \
		--account $$DEPLOYER_ACCOUNT \
		--broadcast \
		--slow

.PHONY: uniV4SellMany
uniV4SellMany:
	@forge script script/uniswapv4hook/SellMany.s.sol:SellMany \
		--rpc-url $$RPC_URL \
		--account $$DEPLOYER_ACCOUNT \
		--broadcast \
		--slow

.PHONY: uniV4Buy
uniV4Buy:
	@forge script script/uniswapv4hook/SingleBuy.s.sol:SingleBuy \
		--rpc-url $$RPC_URL \
		--account $$DEPLOYER_ACCOUNT \
		--broadcast \
		--slow \
		-vvvv

.PHONY: uniV4Sell
uniV4Sell:
	@forge script script/uniswapv4hook/SingleSell.s.sol:SingleSell \
		--rpc-url $$RPC_URL \
		--account $$DEPLOYER_ACCOUNT \
		--broadcast \
		--slow

# -----------------------------------------------------------------------------
# Help Command

.PHONY: help
help: # Show help for each of the Makefile recipes
	@grep -E '^[a-zA-Z0-9 -]+:.*#'  Makefile | sort | while read -r l; do printf "\033[1;32m$$(echo $$l | cut -f 1 -d':')\033[00m:$$(echo $$l | cut -f 2- -d'#')\n"; done
