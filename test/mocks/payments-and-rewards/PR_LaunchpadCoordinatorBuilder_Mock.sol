// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Dependencies
import {
    PR_LaunchpadCoordinatorBuilder
} from "@pr/PR_LaunchpadCoordinatorBuilder.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {
    PR_ILaunchpadCoordinatorBuilder
} from "@pr/interfaces/PR_ILaunchpadCoordinatorBuilder.sol";
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";
import {
    PR_IProportionalRewardStakingExternal
} from "@pr/interfaces/PR_IProportionalRewardStakingExternal.sol";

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
    VM_MultiAssetVaultRewarder_Mock
} from "@mocks/vault-management/VM_MultiAssetVaultRewarderMock.sol";
import {
    PR_ProportionalRewardStakingExternal_Mock
} from "@mocks/payments-and-rewards/PR_ProportionalRewardStakingExternal_Mock.sol";

/**
 * @title   PR_LaunchpadCoordinatorBuilder Mock
 *
 * @notice  Mock version of PR_LaunchpadCoordinatorBuilder for testing purposes.
 *          Returns a mock orchestrator instead of creating a real one.
 *
 * @author  Mosaic
 */
contract PR_LaunchpadCoordinatorBuilder_Mock is PR_LaunchpadCoordinatorBuilder {
    //--------------------------------------------------------------------------
    // Storage

    /// @dev    Mock orchestrator to return
    CP_IWorkflowCoordinator public mockOrchestrator;
    /// @dev    Mock vault to return
    address public mockVault;
    /// @dev    Flag to control whether to return zero vault
    bool public returnZeroVault;
    /// @dev    Real funding manager to use for E2E tests
    address public realFundingManager;

    /// @dev    Pool Manager mock for E2E tests
    address public poolManagerMock;

    //--------------------------------------------------------------------------
    // Constructor

    constructor() {
        mockOrchestrator = new CP_WorkflowCoordinatorMock(address(this));
        // Use a default vault address for testing
        mockVault = address(0x1234567890123456789012345678901234567890);

        // Set a mock funding manager to avoid zero address issues
        VM_VaultManagerMock mockFundingManager = new VM_VaultManagerMock();
        CP_WorkflowCoordinatorMock(address(mockOrchestrator))
            .setFundingManager(address(mockFundingManager));
    }

    //--------------------------------------------------------------------------
    // Override Functions

    /// @notice Override createOrchestrator to return mock orchestrator
    function createOrchestrator(
        address creator,
        uint threshold,
        BondingCurveParams memory bondingCurveParams,
        uint maxSupply,
        uint vaultAllocationBps,
        address issuanceTokenAddress,
        address strategyExecutorAddress,
        address orchestratorFactory
    ) external override returns (CP_IWorkflowCoordinator orchestrator) {
        // Create a new mock orchestrator for each call to ensure uniqueness
        CP_WorkflowCoordinatorMock newOrchestrator =
            new CP_WorkflowCoordinatorMock(address(this));

        // Use real funding manager if available, otherwise use mock
        if (realFundingManager != address(0)) {
            newOrchestrator.setFundingManager(realFundingManager);
        } else {
            // Set a mock funding manager to avoid zero address issues
            VM_VaultManagerMock mockFundingManager = new VM_VaultManagerMock();

            // Configure the mock with the correct token and issuance token
            // For E2E tests, we need to use the real tokens from the test environment
            // This will be set up by the factory when it calls setIssuanceToken

            newOrchestrator.setFundingManager(address(mockFundingManager));
        }

        // Set a mock authorizer to satisfy E2E tests
        AG_AuthorizerMock mockAuthorizer = new AG_AuthorizerMock();
        newOrchestrator.setAuthorizer(address(mockAuthorizer));

        // Set a mock payment processor to satisfy E2E tests
        PR_PaymentProcessorMock mockPaymentProcessor =
            new PR_PaymentProcessorMock();
        newOrchestrator.setPaymentProcessor(address(mockPaymentProcessor));

        // Add mock modules for vault and staker
        VM_MultiAssetVaultRewarder_Mock vaultModule =
            new VM_MultiAssetVaultRewarder_Mock();
        PR_ProportionalRewardStakingExternal_Mock stakerModule =
            new PR_ProportionalRewardStakingExternal_Mock();

        // Add modules to the orchestrator (no initialization needed for mocks)
        newOrchestrator.addModuleForTesting(address(vaultModule));
        newOrchestrator.addModuleForTesting(address(stakerModule));

        return newOrchestrator;
    }

    /// @notice Set the vault address for testing
    function setMockVault(address vault) external {
        mockVault = vault;
    }

    /// @notice Set whether to return zero vault
    function setReturnZeroVault(bool zero) external {
        returnZeroVault = zero;
    }

    /// @notice Set the real funding manager for E2E tests
    function setRealFundingManager(address fundingManager) external {
        realFundingManager = fundingManager;
    }

    /// @notice Set the Pool Manager mock for E2E tests
    function setPoolManagerMock(address poolManager) external {
        poolManagerMock = poolManager;
    }
}
