// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {
    CP_IModule,
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IModule.sol";
import {CP_IBeacon} from "@cp/interfaces/CP_IBeacon.sol";

interface CP_IModuleImplementationMock {
    /// @dev    Returns the Version of the Implementation
    function getMockVersion() external pure returns (uint);
}

