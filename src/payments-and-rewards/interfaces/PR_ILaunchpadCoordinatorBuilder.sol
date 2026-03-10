// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

// Internal Interfaces
import {
    CP_ICoordinatorFactory
} from "@cp/interfaces/CP_ICoordinatorFactory.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";

interface PR_ILaunchpadCoordinatorBuilder {
    // ========================================================================
    // Structs

    /// @notice Struct for the issuance token parameters.
    /// @param positionManager The position manager.
    /// @param collateralToken The collateral token.
    /// @param feeVault The fee vault.
    /// @param launchpadBcMetadata The metadata for the launchpad bonding
    ///        curve.
    struct ConfigData {
        address positionManager;
        address collateralToken;
        address feeVault;
        CP_IModule.Metadata launchpadBcMetadata;
    }

    /// @notice Struct used to store information about the bonding curve
    ///         properties.
    /// @param reserveRatioForBuying The reserve ratio, expressed in PPM, used
    ///        for issuance on the bonding curve.
    /// @param reserveRatioForSelling The reserve ratio, expressed in PPM, used
    ///        for redeeming on the bonding curve.
    /// @param initialIssuanceSupply The initial virtual issuance token supply.
    /// @param initialCollateralSupply The initial virtual collateral token
    ///        supply.
    struct BondingCurveParams {
        uint32 reserveRatioForBuying;
        uint32 reserveRatioForSelling;
        uint initialIssuanceSupply;
        uint initialCollateralSupply;
    }

    // ========================================================================
    // Public Functions - Mutating Functions

    // ------------------------------------------------------------------------
    // Orchestrator Creation Functions

    /// @notice Creates the orchestrator for the BC workflow.
    /// @param creator_ The address of the creator.
    /// @param threshold_ The threshold for the BC workflow.
    /// @param bondingCurveParams_ The parameters of the bonding curve.
    /// @param maxSupply_ The maximum supply for the BC workflow.
    /// @param vaultAllocationBps_ The vault allocation in basis points.
    /// @param issuanceTokenAddress_ The address of the issuance token.
    /// @param strategyExecutorAddress_ The address of the strategy executor.
    /// @param orchestratorFactory_ The address of the orchestrator factory.
    /// @return orchestrator_ The orchestrator instance.
    function createOrchestrator(
        address creator_,
        uint threshold_,
        BondingCurveParams memory bondingCurveParams_,
        uint maxSupply_,
        uint vaultAllocationBps_,
        address issuanceTokenAddress_,
        address strategyExecutorAddress_,
        address orchestratorFactory_
    ) external returns (CP_IWorkflowCoordinator orchestrator_);
}
