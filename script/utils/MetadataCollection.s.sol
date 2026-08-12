// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

// Interfaces
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";

/**
 * @title Mosaic Metadata Collection
 *
 * @dev Contains metadata for all the modules and contracts in the Mosaic
 *      protocol.
 *
 * @author Mosaic
 */
contract MetadataCollection {
    // ------------------------------------------------------------------------
    // External Contracts

    // Governor
    CP_IModule.Metadata public metadata_CP_ProtocolAdmin = CP_IModule.Metadata(
        1, 0, 0, "https://github.com/33audits/mosaic", "CP_ProtocolAdmin"
    );

    // TransactionForwarder
    CP_IModule.Metadata public metadata_CP_TransactionRelay = CP_IModule.Metadata(
        1, 0, 0, "https://github.com/33audits/mosaic", "CP_TransactionRelay"
    );

    // FeeManager
    CP_IModule.Metadata public metadata_CP_FeeRegistry = CP_IModule.Metadata(
        1, 0, 0, "https://github.com/33audits/mosaic", "CP_FeeRegistry"
    );

    // ------------------------------------------------------------------------
    // Factories

    // ModuleFactory
    CP_IModule.Metadata public metadata_CP_ModuleFactory = CP_IModule.Metadata(
        1, 0, 0, "https://github.com/33audits/mosaic", "CP_ModuleFactory"
    );

    // OrchestratorFactory
    CP_IModule.Metadata public metadata_CP_CoordinatorFactory =
        CP_IModule.Metadata(
            1,
            0,
            0,
            "https://github.com/33audits/mosaic",
            "CP_CoordinatorFactory"
        );

    // KPIRewarderFactory
    CP_IModule.Metadata public metadata_WF_KPIRewarder = CP_IModule.Metadata(
        2, 0, 0, "https://github.com/33audits/mosaic", "WF_KPIRewarder"
    );

    // BountyFactory
    CP_IModule.Metadata public metadata_WF_Bounty = CP_IModule.Metadata(
        1, 0, 0, "https://github.com/33audits/mosaic", "WF_Bounty"
    );

    // Staking Workflow
    CP_IModule.Metadata public metadata_WF_Staking = CP_IModule.Metadata(
        1, 0, 0, "https://github.com/33audits/mosaic", "WF_Staking"
    );

    // ------------------------------------------------------------------------
    // Orchestrator

    // Orchestrator
    CP_IModule.Metadata public metadata_CP_WorkflowCoordinator =
        CP_IModule.Metadata(
            1,
            0,
            0,
            "https://github.com/33audits/mosaic",
            "CP_WorkflowCoordinator"
        );

    // ------------------------------------------------------------------------
    // Authorizer

    // RoleAuthorizer
    CP_IModule.Metadata public metadata_AG_Roles = CP_IModule.Metadata(
        1, 0, 0, "https://github.com/33audits/mosaic", "AG_Roles"
    );

    // TokenGatedRoleAuthorizer
    CP_IModule.Metadata public metadata_AG_TokenGatedRoles = CP_IModule.Metadata(
        1, 0, 0, "https://github.com/33audits/mosaic", "AG_TokenGatedRoles"
    );

    // VotingRoles
    CP_IModule.Metadata public metadata_AG_Voting = CP_IModule.Metadata(
        1, 0, 0, "https://github.com/33audits/mosaic", "AG_Voting"
    );

    // ------------------------------------------------------------------------
    // Funding Manager

    // BancorRedeemingVirtualSupplyFundingManager
    CP_IModule.Metadata public metadata_VM_QuadraticVirtualSupplyRedemption =
        CP_IModule.Metadata(
            1,
            0,
            0,
            "https://github.com/33audits/mosaic",
            "VM_QuadraticVirtualSupplyRedemption"
        );

    // RestrictedBancorRedeemingVirtualSupplyFundingManager
    CP_IModule.Metadata public metadata_VM_QuadraticRedemptionRestricted =
        CP_IModule.Metadata(
            1,
            0,
            0,
            "https://github.com/33audits/mosaic",
            "VM_QuadraticRedemptionRestricted"
        );

    // DepositVaultFundingManager
    CP_IModule.Metadata public metadata_VM_DepositVault = CP_IModule.Metadata(
        1, 0, 0, "https://github.com/33audits/mosaic", "VM_DepositVault"
    );

    // OneBookVault
    CP_IModule.Metadata public metadata_VM_OneBookVault = CP_IModule.Metadata(
        1, 0, 0, "https://github.com/33audits/mosaic", "VM_OneBookVault"
    );

    // MultiAssetVault
    CP_IModule.Metadata public metadata_VM_MultiAssetVault = CP_IModule.Metadata(
        2, 0, 0, "https://github.com/33audits/mosaic", "VM_MultiAssetVault"
    );

    // MultiAssetVault
    CP_IModule.Metadata public metadata_VM_MultiAssetVaultRewarder =
        CP_IModule.Metadata(
            2,
            0,
            0,
            "https://github.com/33audits/mosaic",
            "VM_MultiAssetVaultRewarder"
        );

    // QuadraticLaunchpad
    CP_IModule.Metadata public metadata_VM_QuadraticLaunchpad =
        CP_IModule.Metadata({
            majorVersion: 1,
            minorVersion: 0,
            patchVersion: 0,
            url: "https://github.com/33audits/mosaic",
            title: "VM_QuadraticLaunchpad"
        });

    // QuadraticLaunchpadRequiresFactory
    CP_IModule.Metadata public metadata_VM_QuadraticLaunchpadRequiresFactory =
        CP_IModule.Metadata({
            majorVersion: 1,
            minorVersion: 0,
            patchVersion: 0,
            url: "https://github.com/33audits/mosaic",
            title: "VM_QuadraticLaunchpadRequiresFactory"
        });

    // ------------------------------------------------------------------------
    // Logic Module

    // Bounties
    CP_IModule.Metadata public metadata_PR_BountyClient = CP_IModule.Metadata(
        1, 0, 0, "https://github.com/33audits/mosaic", "PR_BountyClient"
    );

    // KPIRewarder
    CP_IModule.Metadata public metadata_PR_KPIRewarderClient =
        CP_IModule.Metadata(
            1,
            0,
            0,
            "https://github.com/33audits/mosaic",
            "PR_KPIRewarderClient"
        );

    // PaymentRouter
    CP_IModule.Metadata public metadata_PR_PaymentRouterClient =
        CP_IModule.Metadata(
            1,
            0,
            0,
            "https://github.com/33audits/mosaic",
            "PR_PaymentRouterClient"
        );

    // RecurringPayments
    CP_IModule.Metadata public metadata_PR_RecurringPaymentsClient =
        CP_IModule.Metadata(
            1,
            0,
            0,
            "https://github.com/33audits/mosaic",
            "PR_RecurringPaymentsClient"
        );

    // Staking
    CP_IModule.Metadata public metadata_PR_StakingClient = CP_IModule.Metadata(
        1, 0, 0, "https://github.com/33audits/mosaic", "PR_StakingClient"
    );

    // ------------------------------------------------------------------------
    // Payment Processor

    // SimplePaymentProcessor
    CP_IModule.Metadata public metadata_PR_SimplePaymentProcessor =
        CP_IModule.Metadata(
            1,
            0,
            0,
            "https://github.com/33audits/mosaic",
            "PR_SimplePaymentProcessor"
        );

    // StreamingPaymentProcessor
    CP_IModule.Metadata public metadata_PR_StreamingPaymentProcessor =
        CP_IModule.Metadata(
            1,
            0,
            0,
            "https://github.com/33audits/mosaic",
            "PR_StreamingPaymentProcessor"
        );

    // CP_EventBus
    CP_IModule.Metadata public metadata_CP_EventBus = CP_IModule.Metadata(
        1, 0, 0, "https://github.com/33audits/mosaic", "CP_EventBus"
    );

    // LaunchpadCoordinatorBuilder
    CP_IModule.Metadata public metadata_PR_LaunchpadCoordinatorBuilder =
        CP_IModule.Metadata(
            1,
            0,
            0,
            "https://github.com/33audits/mosaic",
            "PR_LaunchpadCoordinatorBuilder"
        );

    // ProportionalRewardStakingExternal
    CP_IModule.Metadata public metadata_PR_ProportionalRewardStakingExternal =
        CP_IModule.Metadata(
            2,
            0,
            0,
            "https://github.com/33audits/mosaic",
            "PR_ProportionalRewardStakingExternal"
        );

    // PR_PoolCreatorUniswap
    CP_IModule.Metadata public metadata_PR_PoolCreatorUniswap =
        CP_IModule.Metadata({
            majorVersion: 1,
            minorVersion: 0,
            patchVersion: 0,
            url: "https://github.com/33audits/mosaic",
            title: "PR_PoolCreatorUniswap"
        });

    // ExpectingPayment
    CP_IModule.Metadata public metadata_PR_ExpectingPayment = CP_IModule.Metadata(
        2, 0, 0, "https://github.com/33audits/mosaic", "PR_ExpectingPayment"
    );

    // Launchpad
    CP_IModule.Metadata public metadata_WF_Launchpad = CP_IModule.Metadata(
        2, 0, 0, "https://github.com/33audits/mosaic", "WF_Launchpad"
    );

    // LaunchpadRequiresStaking
    CP_IModule.Metadata public metadata_WF_LaunchpadRequiresStaking =
        CP_IModule.Metadata(
            1,
            0,
            0,
            "https://github.com/33audits/mosaic",
            "WF_LaunchpadRequiresStaking"
        );

    // FM_UniswapV4Hook_CLMM_v1
    CP_IModule.Metadata public metadata_FM_UniswapV4Hook_CLMM_v1 =
        CP_IModule.Metadata(
            1,
            0,
            0,
            "https://github.com/33audits/mosaic",
            "PR_GraduationRangeManager"
        );

    // VM_Hook_CLMM
    CP_IModule.Metadata public metadata_VM_Hook_CLMM = CP_IModule.Metadata(
        1, 0, 0, "https://github.com/33audits/mosaic", "VM_Hook_CLMM"
    );

    // PR_GraduationRangeManager
    CP_IModule.Metadata public metadata_PR_GraduationRangeManager =
        CP_IModule.Metadata(
            1,
            0,
            0,
            "https://github.com/33audits/mosaic",
            "PR_GraduationRangeManager"
        );

    // PR_V4LiquidityOperator
    CP_IModule.Metadata public metadata_PR_V4LiquidityOperator =
        CP_IModule.Metadata(
            1,
            0,
            0,
            "https://github.com/33audits/mosaic",
            "PR_V4LiquidityOperator"
        );

    // PR_SlugCoverageManager
    CP_IModule.Metadata public metadata_PR_SlugCoverageManager =
        CP_IModule.Metadata(
            1,
            0,
            0,
            "https://github.com/33audits/mosaic",
            "PR_SlugCoverageManager"
        );

    // PR_SlugCurveAmountCalculator_Quadratic
    CP_IModule.Metadata public metadata_PR_SlugCurveAmountCalculator_Quadratic =
        CP_IModule.Metadata(
            1,
            0,
            0,
            "https://github.com/33audits/mosaic",
            "PR_SlugCurveAmountCalculator_Quadratic"
        );

    // PR_SlugLiquidityParametersCalculator
    CP_IModule.Metadata public metadata_PR_SlugLiquidityParametersCalculator =
        CP_IModule.Metadata(
            1,
            0,
            0,
            "https://github.com/33audits/mosaic",
            "PR_SlugLiquidityParametersCalculator"
        );

    // WF_HookClmm
    CP_IModule.Metadata public metadata_WF_HookClmm = CP_IModule.Metadata(
        1, 0, 0, "https://github.com/33audits/mosaic", "WF_HookClmm"
    );
}
