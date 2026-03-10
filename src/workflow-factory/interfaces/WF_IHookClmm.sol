// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

import {IERC20} from "@oz/token/ERC20/IERC20.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {VM_IHook_CLMM} from "@vm/interfaces/VM_IHook_CLMM.sol";
import {
    IPositionManager
} from "@uniswap/v4-periphery/src/interfaces/IPositionManager.sol";
import {
    PR_ISlugCoverageManager
} from "@pr/interfaces/PR_ISlugCoverageManager.sol";
import {
    PR_IGraduationRangeManager
} from "@pr/interfaces/PR_IGraduationRangeManager.sol";

/**
 * @title   Mosaic Hook CLMM Workflow Factory Interface
 *
 * @notice  Interface for the Hook CLMM Workflow Factory module that handles
 *          the creation of Hook CLMM workflows.
 *
 * @dev     This interface defines the structs, events, and errors for the Hook CLMM
 *          Factory module, which manages the creation of Hook CLMM workflows.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @custom:version 1.0.0
 * @author  Mosaic
 */
interface WF_IHookClmm {
    // ========================================================================
    // Structs

    /// @notice Configuration struct for creating a Hook CLMM workflow.
    struct HookClmmWorkflowConfig {
        // VM_Hook_CLMM
        IERC20 curveToken;
        IPoolManager poolManager;
        VM_IHook_CLMM.TickGeometryConfig tickGeometryConfig;
        VM_IHook_CLMM.FeeConfig feeConfig;
        VM_IHook_CLMM.TokenConfig tokenConfig;
        // AG_Roles
        address creator;
        // PR_SlugPositionManager
        IPositionManager positionManager;
        // PR_SlugCoverageManager
        PR_ISlugCoverageManager.RebalancingConfig rebalancingConfig;
        // PR_GraduationRangeManager
        PR_IGraduationRangeManager.GraduationConfig graduationConfig;
    }

    // ========================================================================
    // Errors

    // ------------------------------------------------------------------------
    // Config Validation Errors

    /// @notice Thrown when an address in the config is zero or invalid.
    error WF_HookClmm__InvalidConfigAddress();

    /// @notice Thrown when SupplyConfig has invalid values (maxSupply or targetTokenSells zero/invalid).
    error WF_HookClmm__InvalidSupplyConfig();

    /// @notice Thrown when TickGeometryConfig has invalid values (e.g. gamma zero).
    error WF_HookClmm__InvalidTickGeometryConfig();

    /// @notice Thrown when FeeConfig has invalid values (protocolFeeBps > 10000 or treasury zero when fee > 0).
    error WF_HookClmm__InvalidFeeConfig();

    /// @notice Thrown when TokenConfig has invalid values (zero addresses, mismatch with curveToken).
    error WF_HookClmm__InvalidTokenConfig();

    /// @notice Thrown when RebalancingConfig has invalid values (slugRangeWidth, gamma relation, or overflow risk).
    error WF_HookClmm__InvalidRebalancingConfig();

    // ------------------------------------------------------------------------
    // Quadratic Supply Calculator Errors

    /// @notice Thrown when target price is zero
    error TargetPriceZero();
    /// @notice Thrown when gamma or slugRangeWidth is zero
    error InvalidGammaOrSlugRangeWidth();
    /// @notice Thrown when maxSupply is zero
    error MaxSupplyZero();

    // ========================================================================
    // Events

    /// @notice Emitted when a new Hook CLMM workflow is created.
    /// @param  orchestratorId_ The ID of the created orchestrator.
    /// @param  orchestrator_ The address of the created orchestrator.
    /// @param  creator_ The address that created the workflow.
    event HookClmmWorkflowCreated(
        uint indexed orchestratorId_,
        address indexed orchestrator_,
        address indexed creator_
    );

    // ========================================================================
    // Public Functions - Getter Functions

    // ------------------------------------------------------------------------
    // Price / Tick

    /// @notice Returns the Uniswap V4 tick for a given price (18 decimals, 1e18 = 1:1).
    /// @param  targetPrice_ The target price.
    /// @param  isToken0_  True if curve token is token0 in the pool.
    /// @param  tickSpacing_ The tick spacing to round to.
    /// @return tick      Uniswap tick at that price.
    function getTickAtPrice(
        uint targetPrice_,
        bool isToken0_,
        int24 tickSpacing_
    ) external pure returns (int24 tick);

    // ========================================================================
    // Public Functions - Mutating Functions

    // ------------------------------------------------------------------------
    // Workflow Creation

    /// @notice Creates a Hook CLMM workflow.
    /// @param  config_ The configuration for the Hook CLMM workflow.
    /// @return orchestrator_ The address of the created orchestrator.
    function createHookClmmWorkflow(HookClmmWorkflowConfig calldata config_)
        external
        returns (address orchestrator_);
}
