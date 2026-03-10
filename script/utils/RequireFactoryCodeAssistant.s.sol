// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import "forge-std/Script.sol";

/**
 * @title RequireFactoryCodeAssistant
 * @notice Abstract contract providing utilities for contract code manipulation
 * @dev This contract provides reusable functions for updating contract code
 *      and compiling contracts with custom configurations
 */
abstract contract RequireFactoryCodeAssistant is Script {
    /**
     * @notice Updates the FACTORY_ADDRESS address in VM_FactoryAddressHolder.sol
     * @param launchpadFactoryAddress The new factory address to set
     */
    function updateLaunchpadFactoryAddressInCode(address launchpadFactoryAddress)
        internal
    {
        // Read the original contract code
        string memory contractPath =
            "src/vault-management/VM_FactoryAddressHolder.sol";
        string memory contractCode = vm.readFile(contractPath);

        // Find the line with FACTORY_ADDRESS and the first 0x occurrence
        string[] memory lines = vm.split(contractCode, "\n");
        string memory updatedCode = "";
        bool foundFactoryLine = false;
        bool foundFirst0x = false;
        string memory replacementText = string.concat(
            "    address internal constant FACTORY_ADDRESS =\n",
            "        ",
            vm.toString(launchpadFactoryAddress),
            "; // This line is automatically replaced with the actual address by the Factory."
        );

        for (uint i = 0; i < lines.length; i++) {
            string memory line = lines[i];
            bool isLastLine = (i == lines.length - 1);

            // Check if this line contains FACTORY_ADDRESS by checking if it's not empty after removing FACTORY_ADDRESS
            string memory lineWithoutLaunchpadFactory =
                vm.replace(line, "FACTORY_ADDRESS", "");
            if (
                !foundFirst0x
                    && keccak256(bytes(line))
                        != keccak256(bytes(lineWithoutLaunchpadFactory))
            ) {
                foundFactoryLine = true;
                updatedCode = string.concat(updatedCode, replacementText);
                if (!isLastLine) {
                    updatedCode = string.concat(updatedCode, "\n");
                }
                continue;
            }

            // If we found FACTORY_ADDRESS line and this line contains 0x, it's the address line
            string memory lineWithout0x = vm.replace(line, "0x", "");
            if (
                foundFactoryLine && !foundFirst0x
                    && keccak256(bytes(line)) != keccak256(bytes(lineWithout0x))
            ) {
                foundFirst0x = true;
                // Skip this line as it will be replaced by the replacementText above
                continue;
            }

            // If we found both, continue normally
            if (foundFactoryLine && foundFirst0x) {
                updatedCode = string.concat(updatedCode, line);
                if (!isLastLine) {
                    updatedCode = string.concat(updatedCode, "\n");
                }
            } else if (!foundFactoryLine) {
                updatedCode = string.concat(updatedCode, line);
                if (!isLastLine) {
                    updatedCode = string.concat(updatedCode, "\n");
                }
            }
        }

        // Write the updated file
        vm.writeFile(contractPath, updatedCode);
    }

    /**
     * @notice Compiles the original contract file and returns its bytecode
     * @return bytecode The compiled bytecode
     */
    function compileLaunchpadContract()
        internal
        returns (bytes memory bytecode)
    {
        // Compile the original contract file
        string[] memory compileCmd = new string[](4);
        compileCmd[0] = "forge";
        compileCmd[1] = "inspect";
        compileCmd[2] =
            "src/vault-management/VM_QuadraticLaunchpadRequiresFactory.sol:VM_QuadraticLaunchpadRequiresFactory";
        compileCmd[3] = "bytecode";

        bytecode = vm.ffi(compileCmd);
    }
}
