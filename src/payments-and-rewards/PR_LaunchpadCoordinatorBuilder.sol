// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// External Interfaces
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

// Internal Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";
import {
    CP_ICoordinatorFactory
} from "@cp/interfaces/CP_ICoordinatorFactory.sol";
import {
    VM_IQuadraticVirtualSupplyRedemption
} from "@vm/interfaces/VM_IQuadraticVirtualSupplyRedemption.sol";
import {
    PR_ILaunchpadCoordinatorBuilder
} from "@pr/interfaces/PR_ILaunchpadCoordinatorBuilder.sol";
import {
    PR_IProportionalRewardStakingExternal
} from "@pr/interfaces/PR_IProportionalRewardStakingExternal.sol";

// Internal Dependencies
import {CP_Module} from "@cp/CP_Module.sol";
import {B_QuadraticFormula} from "@base/B_QuadraticFormula.sol";
import {WF_Dependencies} from "@wf/WF_Dependencies.sol";

/**
 * @title   Mosaic Launchpad Bonding Curve Config Builder
 *
 * @notice  Logic module for creating bonding curve workflow configurations.
 *          Provides methods to generate module configurations for orchestrator
 *          deployment with bonding curve functionality.
 *
 * @dev     Extends {CP_Module} and implements {PR_ILaunchpadCoordinatorBuilder}
 *          to handle configuration building for bonding curve workflows.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */
contract PR_LaunchpadCoordinatorBuilder is
    PR_ILaunchpadCoordinatorBuilder,
    CP_Module,
    WF_Dependencies
{
    /// @inheritdoc CP_Module
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(CP_Module)
        returns (bool)
    {
        return interfaceId == type(PR_ILaunchpadCoordinatorBuilder).interfaceId
            || super.supportsInterface(interfaceId);
    }

    // ========================================================================
    // Storage

    // ------------------------------------------------------------------------
    // State Variables

    /// @notice The config data for the BC orchestrator builder
    ConfigData internal _configData;

    // ------------------------------------------------------------------------
    // Storage Gap

    /// @dev Storage gap for future upgrades.
    uint[50] private __gap;

    // ========================================================================
    // Initialization Functions

    /// @inheritdoc CP_Module
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        bytes memory configData_
    ) external override(CP_Module) initializer {
        __Module_init(orchestrator_, metadata);

        (_configData) = abi.decode(configData_, (ConfigData));

        // Validate addresses
        if (_configData.feeVault == address(0)) {
            revert Module__InvalidAddress();
        }
    }

    // ========================================================================
    // Public Functions - Getter Functions

    // ------------------------------------------------------------------------
    // Configuration Getters

    /// @notice Returns the config data for the BC orchestrator builder.
    /// @return configData_ The config data struct.
    function configData()
        external
        view
        returns (ConfigData memory configData_)
    {
        return _configData;
    }

    // ========================================================================
    // Public Functions - Mutating Functions

    // ------------------------------------------------------------------------
    // Orchestrator Creation Functions

    /// @inheritdoc PR_ILaunchpadCoordinatorBuilder
    function createOrchestrator(
        address creator_,
        uint threshold_,
        BondingCurveParams memory bondingCurveParams_,
        uint maxSupply_,
        uint vaultAllocationBps_,
        address issuanceTokenAddress_,
        address strategyExecutorAddress_,
        address orchestratorFactory_
    ) external virtual returns (CP_IWorkflowCoordinator orchestrator_) {
        VM_IQuadraticVirtualSupplyRedemption.BondingCurveProperties memory
            bondingCurveProperties =
            _createBondingCurveProperties(bondingCurveParams_);

        orchestrator_ = _deployOrchestrator(
            creator_,
            threshold_,
            maxSupply_,
            vaultAllocationBps_,
            bondingCurveProperties,
            issuanceTokenAddress_,
            strategyExecutorAddress_,
            orchestratorFactory_
        );
    }

    // ========================================================================
    // Internal Functions

    // ------------------------------------------------------------------------
    // Bonding Curve Configuration Functions

    function _createBondingCurveProperties(BondingCurveParams memory bondingCurveParams_)
        internal
        returns (VM_IQuadraticVirtualSupplyRedemption
                    .BondingCurveProperties memory)
    {
        address quadraticFormula = address(new B_QuadraticFormula());
        return VM_IQuadraticVirtualSupplyRedemption.BondingCurveProperties({
            formula: quadraticFormula,
            buyFee: 100, // 1%
            sellFee: 100, // 1%
            buyIsOpen: true,
            sellIsOpen: true,
            reserveRatioForBuying: bondingCurveParams_.reserveRatioForBuying,
            reserveRatioForSelling: bondingCurveParams_.reserveRatioForSelling,
            initialIssuanceSupply: bondingCurveParams_.initialIssuanceSupply,
            initialCollateralSupply: bondingCurveParams_.initialCollateralSupply
        });
    }

    // ------------------------------------------------------------------------
    // Orchestrator Deployment Functions

    function _deployOrchestrator(
        address creator_,
        uint threshold_,
        uint maxSupply_,
        uint vaultAllocationBps_,
        VM_IQuadraticVirtualSupplyRedemption
                .BondingCurveProperties memory bondingCurveProperties_,
        address issuanceTokenAddress_,
        address strategyExecutorAddress_,
        address orchestratorFactory_
    ) internal returns (CP_IWorkflowCoordinator) {
        CP_ICoordinatorFactory.WorkflowConfig memory workflowConfig =
            _createWorkflowConfig();

        (
            CP_ICoordinatorFactory.ModuleConfig memory authorizerConfig,
            CP_ICoordinatorFactory.ModuleConfig memory fundingManagerConfig,
            CP_ICoordinatorFactory.ModuleConfig memory paymentProcessorConfig,
            CP_ICoordinatorFactory.ModuleConfig[] memory optionalModules
        ) = _createModuleConfigs(
            creator_,
            threshold_,
            maxSupply_,
            vaultAllocationBps_,
            bondingCurveProperties_,
            issuanceTokenAddress_,
            strategyExecutorAddress_
        );

        return createOrchestratorWithDependencies(
            orchestratorFactory_,
            workflowConfig,
            fundingManagerConfig,
            authorizerConfig,
            paymentProcessorConfig,
            optionalModules
        );
    }

    // ------------------------------------------------------------------------
    // Workflow Configuration Functions

    function _createWorkflowConfig()
        internal
        pure
        returns (CP_ICoordinatorFactory.WorkflowConfig memory)
    {
        return CP_ICoordinatorFactory.WorkflowConfig({
            independentUpdates: false, independentUpdateAdmin: address(0)
        });
    }

    function _createModuleConfigs(
        address creator_,
        uint threshold_,
        uint maxSupply_,
        uint vaultAllocationBps_,
        VM_IQuadraticVirtualSupplyRedemption
                .BondingCurveProperties memory bondingCurveProperties_,
        address issuanceTokenAddress_,
        address strategyExecutorAddress_
    )
        internal
        view
        returns (
            CP_ICoordinatorFactory.ModuleConfig memory authorizerConfig,
            CP_ICoordinatorFactory.ModuleConfig memory fundingManagerConfig,
            CP_ICoordinatorFactory.ModuleConfig memory paymentProcessorConfig,
            CP_ICoordinatorFactory.ModuleConfig[] memory optionalModules
        )
    {
        authorizerConfig = _createAuthorizerConfig(creator_);
        fundingManagerConfig = _createFundingManagerConfig(
            threshold_,
            maxSupply_,
            vaultAllocationBps_,
            bondingCurveProperties_,
            issuanceTokenAddress_
        );
        paymentProcessorConfig = _createPaymentProcessorConfig();
        optionalModules = _createOptionalModules(
            issuanceTokenAddress_, strategyExecutorAddress_
        );
    }

    function _createAuthorizerConfig(address creator_)
        internal
        pure
        returns (CP_ICoordinatorFactory.ModuleConfig memory)
    {
        return CP_ICoordinatorFactory.ModuleConfig({
            metadata: CP_IModule.Metadata({
                majorVersion: 1,
                minorVersion: 0,
                patchVersion: 0,
                url: "https://github.com/33audits/mosaic",
                title: "AG_Roles"
            }),
            configData: abi.encode(creator_)
        });
    }

    function _createFundingManagerConfig(
        uint threshold_,
        uint maxSupply_,
        uint vaultAllocationBps_,
        VM_IQuadraticVirtualSupplyRedemption
                .BondingCurveProperties memory bondingCurveProperties_,
        address issuanceTokenAddress_
    ) internal view returns (CP_ICoordinatorFactory.ModuleConfig memory) {
        return CP_ICoordinatorFactory.ModuleConfig({
            metadata: _configData.launchpadBcMetadata,
            configData: abi.encode(
                address(issuanceTokenAddress_),
                _configData.collateralToken,
                _configData.feeVault,
                threshold_,
                maxSupply_,
                vaultAllocationBps_,
                bondingCurveProperties_,
                address(0) // vault_ - can be address(0) and set later via
                // _supplyDependencies
            )
        });
    }

    function _createPaymentProcessorConfig()
        internal
        pure
        returns (CP_ICoordinatorFactory.ModuleConfig memory)
    {
        return CP_ICoordinatorFactory.ModuleConfig({
            metadata: CP_IModule.Metadata({
                majorVersion: 1,
                minorVersion: 0,
                patchVersion: 0,
                url: "https://github.com/33audits/mosaic",
                title: "PR_SimplePaymentProcessor"
            }),
            configData: abi.encode()
        });
    }

    // ------------------------------------------------------------------------
    // Module Configuration Functions

    function _createOptionalModules(
        address issuanceTokenAddress_,
        address strategyExecutorAddress_
    ) internal view returns (CP_ICoordinatorFactory.ModuleConfig[] memory) {
        CP_ICoordinatorFactory.ModuleConfig[] memory optionalModules =
            new CP_ICoordinatorFactory.ModuleConfig[](3);

        optionalModules[0] = _createPoolCreatorUniswapConfig();
        optionalModules[1] =
            _createSynthetixStakingConfig(issuanceTokenAddress_);
        optionalModules[2] =
            _createMultiAssetVaultRewarderConfig(strategyExecutorAddress_);

        return optionalModules;
    }

    function _createMultiAssetVaultRewarderConfig(address strategyExecutorAddress_)
        internal
        pure
        returns (CP_ICoordinatorFactory.ModuleConfig memory)
    {
        return CP_ICoordinatorFactory.ModuleConfig({
            metadata: CP_IModule.Metadata({
                majorVersion: 2,
                minorVersion: 0,
                patchVersion: 0,
                url: "https://github.com/33audits/mosaic",
                title: "VM_MultiAssetVaultRewarder"
            }),
            configData: abi.encode(strategyExecutorAddress_)
        });
    }

    function _createPoolCreatorUniswapConfig()
        internal
        view
        returns (CP_ICoordinatorFactory.ModuleConfig memory)
    {
        return CP_ICoordinatorFactory.ModuleConfig({
            metadata: CP_IModule.Metadata({
                majorVersion: 1,
                minorVersion: 0,
                patchVersion: 0,
                url: "https://github.com/33audits/mosaic",
                title: "PR_PoolCreatorUniswap"
            }),
            configData: abi.encode(_configData.positionManager)
        });
    }

    function _createSynthetixStakingConfig(address issuanceTokenAddress_)
        internal
        pure
        returns (CP_ICoordinatorFactory.ModuleConfig memory)
    {
        return CP_ICoordinatorFactory.ModuleConfig({
            metadata: CP_IModule.Metadata({
                majorVersion: 2,
                minorVersion: 0,
                patchVersion: 0,
                url: "https://github.com/33audits/mosaic",
                title: "PR_ProportionalRewardStakingExternal"
            }),
            configData: abi.encode(
                PR_IProportionalRewardStakingExternal.ConfigDataWithoutRewardsToken({
                        stakingToken: IERC20(issuanceTokenAddress_),
                        rewardRate: 100e18 // 100 tokens per second
                    })
            )
        });
    }
}
