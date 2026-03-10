// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Dependencies
import {WF_LaunchpadRequiresStaking} from "@wf/WF_LaunchpadRequiresStaking.sol";
import {
    CP_ICoordinatorFactory
} from "@cp/interfaces/CP_ICoordinatorFactory.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";

/**
 * @title   WF_LaunchpadRequiresStaking Exposed
 *
 * @notice  Exposed version of WF_LaunchpadRequiresStaking for testing purposes.
 *          Exposes internal functions and state variables for testing.
 *
 * @author  Mosaic
 */
contract WF_LaunchpadRequiresStaking_Exposed is WF_LaunchpadRequiresStaking {
    //--------------------------------------------------------------------------
    // Exposed Internal Functions

    // function exposed_createOrchestratorWithCustomSender(
    //     CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig,
    //     CP_ICoordinatorFactory.ModuleConfig memory fundingManagerConfig,
    //     CP_ICoordinatorFactory.ModuleConfig memory authorizerConfig,
    //     CP_ICoordinatorFactory.ModuleConfig memory paymentProcessorConfig,
    //     CP_ICoordinatorFactory.ModuleConfig[] memory optionalModules
    // ) external returns (CP_IWorkflowCoordinator) {
    //     return _createOrchestratorWithCustomSender(
    //         workflowConfig,
    //         fundingManagerConfig,
    //         authorizerConfig,
    //         paymentProcessorConfig,
    //         optionalModules
    //     );
    // }

    //--------------------------------------------------------------------------
    // Exposed State Variables

    function exposed_minAmount() external view returns (uint) {
        return minAmount;
    }

    function exposed_orchestratorFactory() external view returns (address) {
        return address(orchestratorFactory);
    }

    function exposed_stakingConfirmationCreditByOwner(address staker)
        external
        view
        returns (uint8)
    {
        return stakingConfirmationCreditByOwner[staker];
    }

    function exposed_workflowCountByOwner(address creator)
        external
        view
        returns (uint8)
    {
        return workflowCountByOwner[creator];
    }

    function exposed_bcWorkflowAddressById(uint id)
        external
        view
        returns (address)
    {
        return bcWorkflowAddressById[id];
    }

    function exposed_bcWorkflowCount() external view returns (uint) {
        return bcWorkflowCount;
    }
}
