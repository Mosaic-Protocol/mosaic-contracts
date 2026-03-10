// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {
    B_IDependencyReceiver
} from "@base/interfaces/B_IDependencyReceiver.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {IERC165} from "forge-std/interfaces/IERC165.sol";

/**
 * @title DependencyReceiverLib
 * @notice Library for finding dependencies in orchestrators
 * @dev This library provides utility functions to find modules by interface
 *      and to find all dependencies for a dependency receiver. These functions
 *      are used externally and don't need to be part of the contract itself.
 */
library L_DependencyReceiver {
    /**
     * @notice Find all dependencies of a dependency receiver module
     * @param dependencyReceiver_ The dependency receiver to find dependencies for
     * @param orchestrator_ The orchestrator to search in
     * @return dependencies The addresses of all dependencies
     */
    function findAllDependencies(
        B_IDependencyReceiver dependencyReceiver_,
        CP_IWorkflowCoordinator orchestrator_
    ) internal view returns (address[] memory dependencies) {
        bytes4[] memory interfaceIds =
            dependencyReceiver_.getDependencyInterfaceIds();
        dependencies = new address[](interfaceIds.length);
        for (uint j = 0; j < interfaceIds.length; j++) {
            dependencies[j] =
                findModuleByInterface(orchestrator_, interfaceIds[j]);
        }
    }

    /**
     * @notice Find the first module in an orchestrator that supports a specific interface ID
     * @dev Utility method to search through orchestrator modules for a specific interface
     * @param orchestrator_ The orchestrator to search in
     * @param interfaceId_ The interface ID to search for
     * @return The address of the first module that supports the interface, or address(0) if none found
     */
    function findModuleByInterface(
        CP_IWorkflowCoordinator orchestrator_,
        bytes4 interfaceId_
    ) internal view returns (address) {
        address[] memory modules = orchestrator_.listModules();

        for (uint i = 0; i < modules.length; i++) {
            try IERC165(modules[i]).supportsInterface(interfaceId_) returns (
                bool supported
            ) {
                if (supported) {
                    return modules[i];
                }
            } catch {
                // If the call fails, continue to next module
                continue;
            }
        }

        return address(0);
    }
}
