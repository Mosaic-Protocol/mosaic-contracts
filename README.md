# Mosaic Smart Contracts
*Mosaic is the pioneering web3 protocol for token economies, enabling conditional token issuance, dynamic utility management, and token distribution. Build, customize, and innovate with Mosaic's modular logic and extensive web3 interoperability.*

## Installation

The Mosaic smart contracts are developed using the [foundry toolchain](https://getfoundry.sh)

**⚠️ Important: This project requires Foundry version 1.4.4. Version 1.5.1 has known compatibility issues.**

1. Clone the repository
2. `cd` into the repository
3. Install the correct Foundry version:
   ```bash
   foundryup -i 1.4.4
   ```
4. Verify the installation:
   ```bash
   forge --version  # Should show: forge Version: 1.4.4-v1.4.4
   ```
5. Run `make install` to install contract dependencies

## Local Development

### Setting up Environment Variables
Create your .env variable, making a copy from example.env:
```bash
cp example.env .env
```
Follow the instructions there and replace the values if needed.

### Running a Local Network
To deploy and test locally, you'll need a local blockchain network:

```bash
# Start a local Anvil network (in a separate terminal)
make chain

# Or you can fork a network (replace FORK_URL value on .env)
make chain-fork
```

### Deploying to Local Network
Once your local network is running:

```bash
# Deploy using Make command
make deploy
```

## Usage

Common tasks are executed through a `Makefile`. The most common commands are:
* `make build` to compile the project.
* `make test` to run the test suite.
  * Note: _Some of our tests  require a working Sepolia RPC URL, as we test certain contracts via fork testing. We implemented fallbacks for these particular test cases in the code directly, so they will work even without any RPC set in the environment. In the unlikely case that the tests do not work without RPC, please set a working one via `export SEPOLIA_RPC_URL=https://rpc-url-here`._
* `make pre-commit` to ensure all of the development requirements are met, such as
  * the Foundry Formatter has been run.
  * the scripts are all working.
  * the tests all run without any issues.

Additionally, the `Makefile` supports a help command, i.e. `make help`.

```
$ make help
> build                    Build project
> clean                    Remove build artifacts
> test                     Run whole testsuite
> update                   Update dependencies
> [...]
```

## Documentation
The protocol is based on our [technical specification](https://docs.google.com/document/d/1j6WXBZzyYCOfO36ZYvKkgqrO2UAcy0kW5eJeZousn7E), which outlines its architecture and is the foundation of the implementation. Our documentation can be found [here](https://docs.mosaic.build).

## Dependencies
- [OpenZeppelin Contracts](https://github.com/OpenZeppelin/openzeppelin-contracts)
- [OpenZeppelin Upgradeable-Contracts](https://github.com/OpenZeppelin/openzeppelin-contracts-upgradeable)
- [UMAProtocol](https://github.com/UMAprotocol/protocol) (_for the [KPIRewarder Staking Module](./src/modules/logicModule/LM_PC_KPIRewarder_v1.sol)_)

## Contributing
You are considering to contribute to our protocol? Awesome - please refer to our [Contribution Guidelines](./CONTRIBUTING.md) to find our about the processes we established to ensure highest quality within our codebase.

## Security
Our [Security Policy](./SECURITY.md) provides details about our Security Guidelines, audits, and more. If you have discovered a potential security vulnerability within the Mosaic Protocol, please report it to us by emailing [security@mosaic.build](mailto:security@mosaic.build).

-----
_Disclaimer: This is experimental software and is provided on an "as is" and "as available" basis. We do not give any warranties and will not be liable for any loss incurred through any use of this codebase._
