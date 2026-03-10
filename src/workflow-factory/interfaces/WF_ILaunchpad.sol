// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal dependencies
import {T_Issuance} from "@token/T_Issuance.sol";

// Internal Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {
    PR_ILaunchpadCoordinatorBuilder
} from "@pr/interfaces/PR_ILaunchpadCoordinatorBuilder.sol";

/**
 * @title   Mosaic Launchpad Bonding Curve Factory Interface
 *
 * @notice  Interface for the Launchpad Bonding Curve Factory module that handles
 *          the creation of bonding curve workflows.
 *
 * @dev     This interface defines the events and errors for the Launchpad BC Factory
 *          module, which manages the creation of bonding curve workflows.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */
interface WF_ILaunchpad {
    //--------------------------------------------------------------------------
    // Structs

    /// @notice Struct for the issuance token parameters.
    /// @param  name The name of the issuance token.
    /// @param  symbol The symbol of the issuance token.
    /// @param  decimals The decimals of the issuance token.
    /// @param  maxSupply The maximum supply of the issuance token.
    struct IssuanceTokenParams {
        string name;
        string symbol;
        uint8 decimals;
        uint maxSupply;
    }
    //--------------------------------------------------------------------------
    // Errors

    /// @notice Invalid threshold provided for bonding curve creation.
    error WF_Launchpad__InvalidThreshold();

    /// @notice Invalid maximum supply provided for issuance token.
    error WF_Launchpad__InvalidMaxSupply();

    /// @notice Orchestrator builder not set.
    error WF_Launchpad__OrchestratorBuilderNotSet();

    //--------------------------------------------------------------------------
    // Events

    /// @notice Emitted when a new bonding curve workflow is created.
    /// @param  bcWorkflowAddress The address of the created bonding curve workflow.
    /// @param  creator The address of the creator who initiated the workflow.
    event BondingCurveCreated(
        address indexed bcWorkflowAddress, address indexed creator
    );

    /// @notice Creates a bonding curve workflow.
    /// @param  threshold_ The threshold for the bonding curve.
    /// @param  vaultAllocationBps_ The vault allocation in basis points.
    /// @param  strategyExecutorAddress_ The address of the strategy executor.
    /// @param  bondingCurveProperties_ The parameters of the bonding curve.
    /// @param  issuanceTokenParams_ The parameters for the issuance token.
    /// @return orchestrator_ The orchestrator instance.
    /// @return issuanceToken_ The issuance token instance.
    function createWorkflow(
        uint threshold_,
        uint vaultAllocationBps_,
        address strategyExecutorAddress_,
        PR_ILaunchpadCoordinatorBuilder
                .BondingCurveParams memory bondingCurveProperties_,
        IssuanceTokenParams memory issuanceTokenParams_
    )
        external
        returns (
            CP_IWorkflowCoordinator orchestrator_,
            T_Issuance issuanceToken_
        );
}
