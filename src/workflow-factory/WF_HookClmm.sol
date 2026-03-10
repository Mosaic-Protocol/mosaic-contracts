// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// External
import {TickMath} from "v4-core/libraries/TickMath.sol";
import {FixedPoint96} from "v4-core/libraries/FixedPoint96.sol";

// Internal
import {CP_Module} from "@cp/CP_Module.sol";
import {
    CP_ICoordinatorFactory
} from "@cp/interfaces/CP_ICoordinatorFactory.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";
import {WF_IHookClmm} from "@wf/interfaces/WF_IHookClmm.sol";
import {VM_IHook_CLMM} from "@vm/interfaces/VM_IHook_CLMM.sol";
import {
    PR_ISlugCoverageManager
} from "@pr/interfaces/PR_ISlugCoverageManager.sol";
import {
    PR_IGraduationRangeManager
} from "@pr/interfaces/PR_IGraduationRangeManager.sol";
import {L_FixedPointMath} from "@lib/L_FixedPointMath.sol";

/**
 * @title   Mosaic Hook CLMM Workflow Factory
 *
 * @notice  Factory contract for creating Hook CLMM workflows.
 *          Creates orchestrators with VM_Hook_CLMM modules for
 *          managing liquidity on Uniswap V4.
 *
 * @dev     Extends {CP_Module} to integrate with the Mosaic workflow system.
 *          Uses the CoordinatorFactory to create new orchestrators with
 *          the required modules.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @custom:version 1.0.0
 * @author  Mosaic
 */
contract WF_HookClmm is WF_IHookClmm, CP_Module {
    // ========================================================================
    // Storage

    // ------------------------------------------------------------------------
    // State Variables

    /// @dev    The CoordinatorFactory used for creating workflows.
    CP_ICoordinatorFactory private _coordinatorFactory;

    /// @dev    Metadata for the Hook CLMM module.
    CP_IModule.Metadata private _hookClmmMetadata;

    /// @dev    Metadata for the Authorizer module.
    CP_IModule.Metadata private _authorizerMetadata;

    /// @dev    Metadata for the Payment Processor module.
    CP_IModule.Metadata private _paymentProcessorMetadata;

    /// @dev    Metadata for the V4 Liquidity Operator module.
    CP_IModule.Metadata private _v4LiquidityOperatorMetadata;

    /// @dev    Metadata for the Slug Position Manager module.
    CP_IModule.Metadata private _slugPositionManagerMetadata;

    /// @dev    Metadata for the Slug Coverage Manager module.
    CP_IModule.Metadata private _slugCoverageManagerMetadata;

    /// @dev    Metadata for the Slug Curve Amount Calculator module.
    CP_IModule.Metadata private _slugCurveAmountCalculatorMetadata;

    /// @dev    Metadata for the Slug Liquidity Parameters Calculator module.
    CP_IModule.Metadata private _slugLiquidityParametersCalculatorMetadata;

    /// @dev    Metadata for the Graduation Range Manager module.
    CP_IModule.Metadata private _graduationRangeManagerMetadata;

    // ========================================================================
    // Initialization

    // ------------------------------------------------------------------------
    // Initializer

    /// @inheritdoc CP_Module
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        bytes memory configData
    ) external override initializer {
        __WF_HookClmm_Init(
            orchestrator_, metadata, abi.decode(configData, (address))
        );
    }

    // forge-lint: disable-next-line(mixed-case-function)
    function __WF_HookClmm_Init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        address coordinatorFactory_
    ) internal onlyInitializing {
        __Module_init(orchestrator_, metadata);

        if (coordinatorFactory_ == address(0)) {
            revert Module__InvalidAddress();
        }

        _coordinatorFactory = CP_ICoordinatorFactory(coordinatorFactory_);

        // Set default metadata for modules
        _hookClmmMetadata = CP_IModule.Metadata(
            1, 0, 0, "https://github.com/33audits/mosaic", "VM_Hook_CLMM"
        );
        _authorizerMetadata = CP_IModule.Metadata(
            1, 0, 0, "https://github.com/33audits/mosaic", "AG_Roles"
        );
        _paymentProcessorMetadata = CP_IModule.Metadata(
            1,
            0,
            0,
            "https://github.com/33audits/mosaic",
            "PR_SimplePaymentProcessor"
        );
        _v4LiquidityOperatorMetadata = CP_IModule.Metadata(
            1,
            0,
            0,
            "https://github.com/33audits/mosaic",
            "PR_V4LiquidityOperator"
        );
        _slugPositionManagerMetadata = CP_IModule.Metadata(
            1,
            0,
            0,
            "https://github.com/33audits/mosaic",
            "PR_SlugPositionManager"
        );
        _slugCoverageManagerMetadata = CP_IModule.Metadata(
            1,
            0,
            0,
            "https://github.com/33audits/mosaic",
            "PR_SlugCoverageManager"
        );
        _slugCurveAmountCalculatorMetadata = CP_IModule.Metadata(
            1,
            0,
            0,
            "https://github.com/33audits/mosaic",
            "PR_SlugCurveAmountCalculator_Quadratic"
        );
        _slugLiquidityParametersCalculatorMetadata = CP_IModule.Metadata(
            1,
            0,
            0,
            "https://github.com/33audits/mosaic",
            "PR_SlugLiquidityParametersCalculator"
        );
        _graduationRangeManagerMetadata = CP_IModule.Metadata(
            1,
            0,
            0,
            "https://github.com/33audits/mosaic",
            "PR_GraduationRangeManager"
        );
    }

    // ========================================================================
    // Introspection

    /// @inheritdoc CP_Module
    function supportsInterface(bytes4 interfaceId_)
        public
        view
        virtual
        override(CP_Module)
        returns (bool)
    {
        return interfaceId_ == type(WF_IHookClmm).interfaceId
            || super.supportsInterface(interfaceId_);
    }

    // ========================================================================
    // Public Functions - Getter Functions

    // ------------------------------------------------------------------------
    // Price / Tick

    /// @notice Returns the Uniswap V4 tick for a given price (18 decimals, 1e18 = 1:1).
    /// @param  targetPrice_ The target price.
    /// @param  isToken0_ True if curve token is token0 in the pool.
    /// @param  tickSpacing_ The tick spacing to round to.
    /// @return tick     Uniswap tick at that price.
    /// @inheritdoc WF_IHookClmm
    function getTickAtPrice(
        uint targetPrice_,
        bool isToken0_,
        int24 tickSpacing_
    ) external pure returns (int24 tick) {
        uint sqrtTarget = L_FixedPointMath.sqrt(targetPrice_);
        uint160 sqrtPriceX96;
        if (isToken0_) {
            // price = token1/token0 => sqrtPrice = sqrt(price); sqrtTarget is in 9 decimals (sqrt of 1e18)
            if (sqrtTarget == 0) {
                sqrtPriceX96 = 0;
            } else {
                sqrtPriceX96 = _toUint160((sqrtTarget * FixedPoint96.Q96) / 1e9);
            }
        } else {
            // price = token0/token1 => sqrtPrice = 1/sqrt(price)
            if (sqrtTarget == 0) {
                sqrtPriceX96 = type(uint160).max;
            } else {
                sqrtPriceX96 =
                    _toUint160((uint(1e9) * FixedPoint96.Q96) / sqrtTarget);
            }
        }
        tick = TickMath.getTickAtSqrtPrice(sqrtPriceX96);
        tick = _roundToTickSpacing(tick, tickSpacing_);
    }

    // ========================================================================
    // Public Functions - Mutating Functions

    // ------------------------------------------------------------------------
    // Workflow Creation

    /// @notice Creates a Hook CLMM workflow with the specified parameters.
    /// @param  config_ The configuration for the Hook CLMM workflow.
    /// @return orchestrator_ The address of the created orchestrator.
    function createHookClmmWorkflow(HookClmmWorkflowConfig calldata config_)
        external
        virtual
        returns (address orchestrator_)
    {
        _validateHookClmmWorkflowConfig(config_);

        // Create the workflow
        CP_IWorkflowCoordinator newOrchestrator =
            _coordinatorFactory.createOrchestrator(
                CP_ICoordinatorFactory.WorkflowConfig({
                    independentUpdates: false,
                    independentUpdateAdmin: address(0)
                }),
                fundingManagerConfig(config_),
                authorizerConfig(config_),
                paymentProcessorConfig(),
                optionalModulesConfigs(config_)
            );

        orchestrator_ = address(newOrchestrator);

        emit HookClmmWorkflowCreated(
            newOrchestrator.orchestratorId(), orchestrator_, _msgSender()
        );
    }

    // ========================================================================
    // Internal Functions

    // ------------------------------------------------------------------------
    // Price / Tick Helpers

    /// @dev Clamp to uint160 for sqrtPriceX96 (defensive for extreme prices).
    function _toUint160(uint x_) internal pure returns (uint160) {
        if (x_ > type(uint160).max) return type(uint160).max;
        // forge-lint: disable-next-line(unsafe-typecast)
        return uint160(x_);
    }

    /// @notice Rounds a tick to the nearest multiple of tickSpacing (for positive and negative ticks).
    /// @dev    Cast to int24 is safe because rawTick_ and tickSpacing_ are int24; result stays in tick range.
    function _roundToTickSpacing(int24 rawTick_, int24 tickSpacing_)
        internal
        pure
        returns (int24)
    {
        int r = int(rawTick_);
        int s = int(tickSpacing_);
        if (r >= 0) {
            // forge-lint: disable-next-line(unsafe-typecast)
            return int24((r + s / 2) / s * s);
        } else {
            // forge-lint: disable-next-line(unsafe-typecast)
            return int24((r - s / 2) / s * s);
        }
    }

    // ------------------------------------------------------------------------
    // Config Validation

    /// @notice Validates the full Hook CLMM workflow configuration.
    /// @param  config_ The configuration to validate.
    function _validateHookClmmWorkflowConfig(HookClmmWorkflowConfig calldata config_)
        internal
        pure
    {
        _validateAddresses(config_);
        _validateSupplyConfig(config_);
        _validateTickGeometryConfig(config_.tickGeometryConfig);
        _validateFeeConfig(config_.feeConfig);
        _validateTokenConfig(config_);
        _validateRebalancingConfig(
            config_.rebalancingConfig, config_.tickGeometryConfig
        );
    }

    function _validateAddresses(HookClmmWorkflowConfig calldata config_)
        internal
        pure
    {
        if (
            address(config_.curveToken) == address(0)
                || address(config_.poolManager) == address(0)
                || config_.creator == address(0)
                || address(config_.positionManager) == address(0)
        ) {
            revert WF_IHookClmm.WF_HookClmm__InvalidConfigAddress();
        }
    }

    function _validateSupplyConfig(HookClmmWorkflowConfig calldata config_)
        internal
        pure
    {
        uint maxSupply = config_.rebalancingConfig.maxSupply;
        uint targetTokenSells_ = config_.graduationConfig.targetTokenSells;
        if (maxSupply == 0 || targetTokenSells_ == 0) {
            revert WF_IHookClmm.WF_HookClmm__InvalidSupplyConfig();
        }
        if (targetTokenSells_ > maxSupply) {
            revert WF_IHookClmm.WF_HookClmm__InvalidSupplyConfig();
        }
    }

    function _validateTickGeometryConfig(
        VM_IHook_CLMM.TickGeometryConfig calldata cfg_
    ) internal pure {
        if (cfg_.gamma == 0) {
            revert WF_IHookClmm.WF_HookClmm__InvalidTickGeometryConfig();
        }
    }

    function _validateFeeConfig(VM_IHook_CLMM.FeeConfig calldata cfg_)
        internal
        pure
    {
        if (cfg_.protocolFeeBps > 10_000) {
            revert WF_IHookClmm.WF_HookClmm__InvalidFeeConfig();
        }
        if (cfg_.protocolFeeBps > 0 && cfg_.treasury == address(0)) {
            revert WF_IHookClmm.WF_HookClmm__InvalidFeeConfig();
        }
    }

    function _validateTokenConfig(HookClmmWorkflowConfig calldata config_)
        internal
        pure
    {
        VM_IHook_CLMM.TokenConfig calldata tc = config_.tokenConfig;
        if (tc.collateralToken == address(0) || tc.curveToken == address(0)) {
            revert WF_IHookClmm.WF_HookClmm__InvalidTokenConfig();
        }
        if (tc.collateralToken == tc.curveToken) {
            revert WF_IHookClmm.WF_HookClmm__InvalidTokenConfig();
        }
        if (tc.curveToken != address(config_.curveToken)) {
            revert WF_IHookClmm.WF_HookClmm__InvalidTokenConfig();
        }
    }

    function _validateRebalancingConfig(
        PR_ISlugCoverageManager.RebalancingConfig calldata rebalCfg_,
        VM_IHook_CLMM.TickGeometryConfig calldata tickGeomCfg_
    ) internal pure {
        if (rebalCfg_.slugRangeWidth == 0) {
            revert WF_IHookClmm.WF_HookClmm__InvalidRebalancingConfig();
        }
        if (tickGeomCfg_.gamma < rebalCfg_.slugRangeWidth) {
            revert WF_IHookClmm.WF_HookClmm__InvalidRebalancingConfig();
        }
        uint totalWidth =
            uint(rebalCfg_.slugsAhead) * uint(rebalCfg_.slugRangeWidth);
        if (totalWidth > 8_388_607) {
            revert WF_IHookClmm.WF_HookClmm__InvalidRebalancingConfig();
        }
    }

    // ------------------------------------------------------------------------
    // Config Builders

    function fundingManagerConfig(HookClmmWorkflowConfig calldata config_)
        internal
        view
        returns (CP_ICoordinatorFactory.ModuleConfig memory)
    {
        return CP_ICoordinatorFactory.ModuleConfig({
            metadata: _hookClmmMetadata,
            configData: abi.encode(
                config_.curveToken,
                config_.poolManager,
                config_.tickGeometryConfig,
                config_.feeConfig,
                config_.tokenConfig
            )
        });
    }

    function authorizerConfig(HookClmmWorkflowConfig calldata config_)
        internal
        view
        returns (CP_ICoordinatorFactory.ModuleConfig memory)
    {
        return CP_ICoordinatorFactory.ModuleConfig({
            metadata: _authorizerMetadata,
            configData: abi.encode(config_.creator)
        });
    }

    function paymentProcessorConfig()
        internal
        view
        returns (CP_ICoordinatorFactory.ModuleConfig memory)
    {
        return CP_ICoordinatorFactory.ModuleConfig({
            metadata: _paymentProcessorMetadata, configData: abi.encode()
        });
    }

    function optionalModulesConfigs(HookClmmWorkflowConfig calldata config_)
        internal
        view
        returns (CP_ICoordinatorFactory.ModuleConfig[] memory)
    {
        CP_ICoordinatorFactory.ModuleConfig[] memory configs =
            new CP_ICoordinatorFactory.ModuleConfig[](5);
        configs[0] = slugPositionManagerConfig(config_);
        configs[1] = slugCoverageManagerConfig(config_);
        configs[2] = slugCurveAmountCalculatorConfig();
        configs[3] = slugLiquidityParametersCalculatorConfig();
        configs[4] = graduationRangeManagerConfig(config_);
        return configs;
    }

    function slugPositionManagerConfig(HookClmmWorkflowConfig calldata config_)
        internal
        view
        returns (CP_ICoordinatorFactory.ModuleConfig memory)
    {
        return CP_ICoordinatorFactory.ModuleConfig({
            metadata: _v4LiquidityOperatorMetadata,
            configData: abi.encode(config_.positionManager)
        });
    }

    function slugCoverageManagerConfig(HookClmmWorkflowConfig calldata config_)
        internal
        view
        returns (CP_ICoordinatorFactory.ModuleConfig memory)
    {
        return CP_ICoordinatorFactory.ModuleConfig({
            metadata: _slugCoverageManagerMetadata,
            configData: abi.encode(config_.rebalancingConfig)
        });
    }

    function slugCurveAmountCalculatorConfig()
        internal
        view
        returns (CP_ICoordinatorFactory.ModuleConfig memory)
    {
        return CP_ICoordinatorFactory.ModuleConfig({
            metadata: _slugCurveAmountCalculatorMetadata,
            configData: abi.encode()
        });
    }

    function slugLiquidityParametersCalculatorConfig()
        internal
        view
        returns (CP_ICoordinatorFactory.ModuleConfig memory)
    {
        return CP_ICoordinatorFactory.ModuleConfig({
            metadata: _slugLiquidityParametersCalculatorMetadata,
            configData: abi.encode()
        });
    }

    function graduationRangeManagerConfig(HookClmmWorkflowConfig calldata config_)
        internal
        view
        returns (CP_ICoordinatorFactory.ModuleConfig memory)
    {
        return CP_ICoordinatorFactory.ModuleConfig({
            metadata: _graduationRangeManagerMetadata,
            configData: abi.encode(config_.graduationConfig)
        });
    }
}
