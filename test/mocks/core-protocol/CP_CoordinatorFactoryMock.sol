// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {
    CP_ICoordinatorFactory
} from "@cp/interfaces/CP_ICoordinatorFactory.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {CP_IBeacon} from "@cp/interfaces/CP_IBeacon.sol";
import {VM_IVaultManager} from "@vm/interfaces/VM_IVaultManager.sol";
import {AG_IAuthorizer} from "@ag/interfaces/AG_IAuthorizer.sol";
import {PR_IPaymentProcessor} from "@pr/interfaces/PR_IPaymentProcessor.sol";
import {CP_IProtocolAdmin} from "@cp/interfaces/CP_IProtocolAdmin.sol";

// Mocks
import {
    CP_WorkflowCoordinatorMock
} from "@mocks/core-protocol/CP_WorkflowCoordinatorMock.sol";
import {
    VM_VaultManagerMock
} from "@mocks/vault-management/VM_VaultManagerMock.sol";
import {
    AG_AuthorizerMock
} from "@mocks/access-and-governance/AG_AuthorizerMock.sol";
import {
    PR_PaymentProcessorMock
} from "@mocks/payments-and-rewards/PR_PaymentProcessorMock.sol";
import {
    CP_ProtocolAdminMock
} from "@mocks/core-protocol/CP_ProtocolAdminMock.sol";
import {
    CP_ModuleFactoryMock
} from "@mocks/core-protocol/CP_ModuleFactoryMock.sol";

/**
 * @title   OrchestratorFactory Mock
 *
 * @notice  Mock implementation of OrchestratorFactory for testing purposes.
 *          Provides a simple implementation that returns a mock orchestrator.
 *
 * @author  Mosaic
 */
contract CP_CoordinatorFactoryMock is CP_ICoordinatorFactory {
    CP_WorkflowCoordinatorMock public mockOrchestrator;

    constructor() {
        mockOrchestrator = new CP_WorkflowCoordinatorMock(address(0));
    }

    function createOrchestrator(
        WorkflowConfig memory,
        ModuleConfig memory,
        ModuleConfig memory,
        ModuleConfig memory,
        ModuleConfig[] memory
    ) external override returns (CP_IWorkflowCoordinator) {
        // Create a new orchestrator for each call to avoid state conflicts
        CP_WorkflowCoordinatorMock newOrchestrator =
            new CP_WorkflowCoordinatorMock(address(0));

        // Create mock dependencies
        VM_VaultManagerMock mockFundingManager = new VM_VaultManagerMock();

        // Configure the orchestrator with mock funding manager
        newOrchestrator.setFundingManager(address(mockFundingManager));

        return newOrchestrator;
    }

    function beacon() external pure override returns (CP_IBeacon) {
        return CP_IBeacon(address(0));
    }

    function moduleFactory() external pure override returns (address) {
        return address(0);
    }

    function getOrchestratorByID(uint)
        external
        pure
        override
        returns (address)
    {
        return address(0);
    }

    function getOrchestratorIDCounter() external pure override returns (uint) {
        return 0;
    }
}
