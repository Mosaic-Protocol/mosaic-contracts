// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

import "forge-std/Test.sol";

// Scripts
import {MetadataCollection} from "script/utils/MetadataCollection.s.sol";
import {
    RequireFactoryCodeAssistant
} from "script/utils/RequireFactoryCodeAssistant.s.sol";

// Factories
import {CP_ModuleFactory} from "@cp/CP_ModuleFactory.sol";
import {
    CP_ICoordinatorFactory
} from "@cp/interfaces/CP_ICoordinatorFactory.sol";

// Governance
import {CP_ProtocolAdmin} from "@cp/CP_ProtocolAdmin.sol";

// Modules
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";
import {
    VM_QuadraticVirtualSupplyRedemption
} from "@vm/VM_QuadraticVirtualSupplyRedemption.sol";
import {VM_DepositVault} from "@vm/VM_DepositVault.sol";
import {VM_OneBookVault} from "@vm/VM_OneBookVault.sol";
import {B_QuadraticFormula} from "@base/B_QuadraticFormula.sol";
import {PR_SimplePaymentProcessor} from "@pr/PR_SimplePaymentProcessor.sol";
import {
    PR_StreamingPaymentProcessor
} from "@pr/PR_StreamingPaymentProcessor.sol";
import {PR_BountyClient} from "@pr/PR_BountyClient.sol";
import {PR_RecurringPaymentsClient} from "@pr/PR_RecurringPaymentsClient.sol";
import {PR_PaymentRouterClient} from "@pr/PR_PaymentRouterClient.sol";
import {PR_StakingClient} from "@pr/PR_StakingClient.sol";
import {PR_KPIRewarderClient} from "@pr/PR_KPIRewarderClient.sol";
import {AG_Roles} from "@ag/AG_Roles.sol";
import {AG_TokenGatedRoles} from "@ag/AG_TokenGatedRoles.sol";
import {AG_Voting} from "@ag/AG_Voting.sol";
import {WF_KPIRewarder} from "@wf/WF_KPIRewarder.sol";
import {PR_ExpectingPayment} from "@pr/PR_ExpectingPayment.sol";
import {
    VM_QuadraticLaunchpadRequiresFactory
} from "@vm/VM_QuadraticLaunchpadRequiresFactory.sol";
import {WF_LaunchpadRequiresStaking} from "@wf/WF_LaunchpadRequiresStaking.sol";
import {VM_MultiAssetVault} from "@vm/VM_MultiAssetVault.sol";
import {VM_MultiAssetVaultRewarder} from "@vm/VM_MultiAssetVaultRewarder.sol";
import {
    PR_ProportionalRewardStakingExternal
} from "@pr/PR_ProportionalRewardStakingExternal.sol";
import {
    PR_LaunchpadCoordinatorBuilder
} from "@pr/PR_LaunchpadCoordinatorBuilder.sol";
import {PR_PoolCreatorUniswap} from "@pr/PR_PoolCreatorUniswap.sol";
import {VM_Hook_CLMM} from "@vm/VM_Hook_CLMM.sol";
import {PR_V4LiquidityOperator} from "@pr/PR_V4LiquidityOperator.sol";
import {PR_SlugCoverageManager} from "@pr/PR_SlugCoverageManager.sol";
import {
    PR_SlugCurveAmountCalculator_Quadratic
} from "@pr/PR_SlugCurveAmountCalculator_Quadratic.sol";
import {
    PR_SlugLiquidityParametersCalculator
} from "@pr/PR_SlugLiquidityParametersCalculator.sol";
import {PR_GraduationRangeManager} from "@pr/PR_GraduationRangeManager.sol";
import {WF_HookClmm} from "@wf/WF_HookClmm.sol";
import {WF_Bounty} from "@wf/WF_Bounty.sol";
import {WF_Staking} from "@wf/WF_Staking.sol";

// Beacon
import {CP_Beacon, CP_IBeacon} from "@cp/CP_Beacon.sol";

contract E2EModuleRegistry is
    Test,
    MetadataCollection,
    RequireFactoryCodeAssistant
{
    // General Storage and QOL-constants
    CP_ModuleFactory moduleFactory;
    CP_ProtocolAdmin gov;

    address communityMultisig = makeAddr("communityMultisig");
    address teamMultisig = makeAddr("teamMultisig");
    address treasury = makeAddr("treasury");

    address public DEFAULT_BEACON_OWNER = address(0x3BEAC0);

    //--------------------------------------------------------------------------
    // General Module Information
    //--------------------------------------------------------------------------
    // # TEMPLATE
    // Each module should declare:
    //      Module moduleImpl;
    //      CP_Beacon moduleBeacon;
    //      address moduleBeaconOwner = DEFAULT_BEACON_OWNER;
    //      CP_IModule.Metadata moduleMetadata = CP_IModule.Metadata(
    //          1, 1, "https://github.com/33audits/mosaic", "ModuleName"
    //      );
    // And AS A COMMENT:
    // /*
    //  // Example Config:
    //      CP_ICoordinatorFactory.ModuleConfig(
    //          moduleMetadata,
    //          abi.encode(address(this)),
    //
    //      );
    // */
    // Followed by the  setUpModule() function.
    // This config can be copied to the setup function of each specific E2ETest contract and modified accordingly
    //--------------------------------------------------------------------------

    //--------------------------------------------------------------------------
    // Funding Managers
    //--------------------------------------------------------------------------

    // VM_QuadraticVirtualSupplyRedemption

    B_QuadraticFormula formula = new B_QuadraticFormula();

    VM_QuadraticVirtualSupplyRedemption
        bancorVirtualSupplyBondingCurveFundingManagerImpl;

    CP_Beacon bancorVirtualSupplyBondingCurveFundingManagerBeacon;

    /*
        VM_IQuadraticVirtualSupplyRedemption.IssuanceToken memory
            issuanceToken = VM_IQuadraticVirtualSupplyRedemption
                .IssuanceToken({
                name: bytes32(abi.encodePacked("Bonding Curve Token")),
                symbol: bytes32(abi.encodePacked("BCT")),
                decimals: uint8(18)
            });

        VM_IQuadraticVirtualSupplyRedemption.BondingCurveProperties
            memory bc_properties =
            VM_IQuadraticVirtualSupplyRedemption
                .BondingCurveProperties({
                formula: address(formula),
                reserveRatioForBuying: 200_000,
                reserveRatioForSelling: 200_000,
                buyFee: 0,
                sellFee: 0,
                buyIsOpen: true,
                sellIsOpen: true,
                initialIssuanceSupply: 100,
                initialCollateralSupply: 100
            });

        moduleConfigurations.push(
            CP_ICoordinatorFactory.ModuleConfig(
                metadata_VM_QuadraticVirtualSupplyRedemption,
                abi.encode(issuanceToken, bc_properties, token)

            )
        );
    */

    function setUpBancorVirtualSupplyBondingCurveFundingManager() internal {
        // Deploy module implementations.
        bancorVirtualSupplyBondingCurveFundingManagerImpl =
            new VM_QuadraticVirtualSupplyRedemption();

        // Deploy module beacons.
        bancorVirtualSupplyBondingCurveFundingManagerBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_VM_QuadraticVirtualSupplyRedemption.majorVersion,
            address(bancorVirtualSupplyBondingCurveFundingManagerImpl),
            metadata_VM_QuadraticVirtualSupplyRedemption.minorVersion,
            metadata_VM_QuadraticVirtualSupplyRedemption.patchVersion
        );

        // Register modules at moduleFactory.
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_VM_QuadraticVirtualSupplyRedemption,
            CP_IBeacon(bancorVirtualSupplyBondingCurveFundingManagerBeacon)
        );
    }

    //--------------------------------------------------------------------------
    // Deposit Vault

    VM_DepositVault depositVaultImpl;

    CP_Beacon depositVaultBeacon;

    function setUpDepositVaultFundingManager() internal {
        // Deploy module implementations.
        depositVaultImpl = new VM_DepositVault();

        // Deploy module beacons.
        depositVaultBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_VM_DepositVault.majorVersion,
            address(depositVaultImpl),
            metadata_VM_DepositVault.minorVersion,
            metadata_VM_DepositVault.patchVersion
        );

        // Register modules at moduleFactory.
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_VM_DepositVault, CP_IBeacon(depositVaultBeacon)
        );
    }

    //--------------------------------------------------------------------------
    // OneBook Vault

    VM_OneBookVault oneBookVaultImpl;

    CP_Beacon oneBookVaultBeacon;

    function setUpOneBookVault() internal {
        // Deploy module implementations.
        oneBookVaultImpl = new VM_OneBookVault();

        // Deploy module beacons.
        oneBookVaultBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_VM_OneBookVault.majorVersion,
            address(oneBookVaultImpl),
            metadata_VM_OneBookVault.minorVersion,
            metadata_VM_OneBookVault.patchVersion
        );

        // Register modules at moduleFactory.
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_VM_OneBookVault, CP_IBeacon(oneBookVaultBeacon)
        );
    }

    // PR_ExpectingPayment

    PR_ExpectingPayment expectingPaymentImpl;

    CP_Beacon expectingPaymentBeacon;

    /*
    // Example Config:
    CP_ICoordinatorFactory.ModuleConfig expectingPaymentFactoryConfig =
    CP_ICoordinatorFactory.ModuleConfig(
        metadata_PR_ExpectingPayment,
        abi.encode(address(token), startSpan, cliff, endSpan)
    );
    */

    function setUpExpectingPaymentFundingManager() internal {
        // Deploy module implementations.
        expectingPaymentImpl = new PR_ExpectingPayment();

        // Deploy module beacons.
        expectingPaymentBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_PR_ExpectingPayment.majorVersion,
            address(expectingPaymentImpl),
            metadata_PR_ExpectingPayment.minorVersion,
            metadata_PR_ExpectingPayment.patchVersion
        );

        // Register modules at moduleFactory.
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_PR_ExpectingPayment, CP_IBeacon(expectingPaymentBeacon)
        );
    }

    // VM_QuadraticLaunchpadRequiresFactory
    VM_QuadraticLaunchpadRequiresFactory
        bancorLaunchpadUniswapFundingManagerImpl;

    CP_Beacon bancorLaunchpadUniswapFundingManagerBeacon;

    /**
     * @notice Sets up Bancor Launchpad Funding Manager with a specific factory address
     * @param launchpadFactoryAddress The address of the Launchpad Factory to use
     */
    function setUpBancorLaunchpadUniswapFundingManager(address launchpadFactoryAddress)
        internal
    {
        // Update the code with the new factory address and compile it
        updateLaunchpadFactoryAddressInCode(launchpadFactoryAddress);
        bytes memory bytecode = compileLaunchpadContract();

        // Deploy the compiled contract
        address impl;
        assembly {
            impl := create2(0, add(bytecode, 0x20), mload(bytecode), 0)
        }
        require(impl != address(0), "Failed to deploy implementation");

        bancorLaunchpadUniswapFundingManagerImpl =
            VM_QuadraticLaunchpadRequiresFactory(impl);

        // Deploy module beacons.
        bancorLaunchpadUniswapFundingManagerBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_VM_QuadraticLaunchpadRequiresFactory.majorVersion,
            address(bancorLaunchpadUniswapFundingManagerImpl),
            metadata_VM_QuadraticLaunchpadRequiresFactory.minorVersion,
            metadata_VM_QuadraticLaunchpadRequiresFactory.patchVersion
        );

        // Register modules at moduleFactory.
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_VM_QuadraticLaunchpadRequiresFactory,
            CP_IBeacon(bancorLaunchpadUniswapFundingManagerBeacon)
        );
    }

    //--------------------------------------------------------------------------
    // Authorizers
    //--------------------------------------------------------------------------

    // Role Authorizer

    AG_Roles roleAuthorizerImpl;

    CP_Beacon roleAuthorizerBeacon;

    /*
    // Note that AG_Roles owner and manager are the same
    CP_ICoordinatorFactory.ModuleConfig roleAuthorizerFactoryConfig =
    CP_ICoordinatorFactory.ModuleConfig(
        metadata_AG_Roles,
        abi.encode(address(this))
    );
    */
    function setUpRoleAuthorizer() internal {
        // Deploy module implementations.
        roleAuthorizerImpl = new AG_Roles();

        // Deploy module beacons.
        roleAuthorizerBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_AG_Roles.majorVersion,
            address(roleAuthorizerImpl),
            metadata_AG_Roles.minorVersion,
            metadata_AG_Roles.patchVersion
        );

        // Register modules at moduleFactory.
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_AG_Roles, CP_IBeacon(roleAuthorizerBeacon)
        );
    }

    // Token Gated Role Authorizer

    AG_TokenGatedRoles tokenRoleAuthorizerImpl;

    CP_Beacon tokenRoleAuthorizerBeacon;

    /*
    // Note that AG_Roles owner and manager are the same
    CP_ICoordinatorFactory.ModuleConfig tokenRoleAuthorizerFactoryConfig =
    CP_ICoordinatorFactory.ModuleConfig(
        metadata_AG_TokenGatedRoles,
        abi.encode(address(this))
    );
    */

    function setUpTokenGatedRoleAuthorizer() internal {
        // Deploy module implementations.
        tokenRoleAuthorizerImpl = new AG_TokenGatedRoles();

        // Deploy module beacons.
        tokenRoleAuthorizerBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_AG_TokenGatedRoles.majorVersion,
            address(tokenRoleAuthorizerImpl),
            metadata_AG_TokenGatedRoles.minorVersion,
            metadata_AG_TokenGatedRoles.patchVersion
        );

        // Register modules at moduleFactory.
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_AG_TokenGatedRoles, CP_IBeacon(tokenRoleAuthorizerBeacon)
        );
    }

    //--------------------------------------------------------------------------
    // Payment Processors
    //--------------------------------------------------------------------------

    // PR_SimplePaymentProcessor

    PR_SimplePaymentProcessor simplePaymentProcessorImpl;

    CP_Beacon simplePaymentProcessorBeacon;

    /*
     CP_ICoordinatorFactory.ModuleConfig simplePaymentProcessorFactoryConfig =
    CP_ICoordinatorFactory.ModuleConfig(
        metadata_PR_SimplePaymentProcessor,
        bytes("")
    );
    */
    function setUpSimplePaymentProcessor() internal {
        // Deploy module implementations.
        simplePaymentProcessorImpl = new PR_SimplePaymentProcessor();

        // Deploy module beacons.
        simplePaymentProcessorBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_PR_SimplePaymentProcessor.majorVersion,
            address(simplePaymentProcessorImpl),
            metadata_PR_SimplePaymentProcessor.minorVersion,
            metadata_PR_SimplePaymentProcessor.patchVersion
        );

        // Register modules at moduleFactory.
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_PR_SimplePaymentProcessor,
            CP_IBeacon(simplePaymentProcessorBeacon)
        );
    }

    // PR_StreamingPaymentProcessor

    PR_StreamingPaymentProcessor streamingPaymentProcessorImpl;

    CP_Beacon streamingPaymentProcessorBeacon;

    /*
     CP_ICoordinatorFactory.ModuleConfig streamingPaymentProcessorFactoryConfig =
    CP_ICoordinatorFactory.ModuleConfig(
        metadata_PR_StreamingPaymentProcessor,
        bytes(""),
         HAS_NO_DEPENDENCIES, EMPTY_DEPENDENCY_LIST)
    );
    */
    function setUpStreamingPaymentProcessor() internal {
        // Deploy module implementations.
        streamingPaymentProcessorImpl = new PR_StreamingPaymentProcessor();

        // Deploy module beacons.
        streamingPaymentProcessorBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_PR_StreamingPaymentProcessor.majorVersion,
            address(streamingPaymentProcessorImpl),
            metadata_PR_StreamingPaymentProcessor.minorVersion,
            metadata_PR_StreamingPaymentProcessor.patchVersion
        );

        // Register modules at moduleFactory.
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_PR_StreamingPaymentProcessor,
            CP_IBeacon(streamingPaymentProcessorBeacon)
        );
    }

    //--------------------------------------------------------------------------
    // logicModules

    // PR_RecurringPaymentsClient

    PR_RecurringPaymentsClient recurringPaymentManagerImpl;

    CP_Beacon recurringPaymentManagerBeacon;
    /*
    CP_ICoordinatorFactory.ModuleConfig recurringPaymentManagerFactoryConfig =
    CP_ICoordinatorFactory.ModuleConfig(
        metadata_PR_RecurringPaymentsClient,
        abi.encode(1 weeks)
    );
    */

    function setUpRecurringPaymentManager() internal {
        // Deploy module implementations.
        recurringPaymentManagerImpl = new PR_RecurringPaymentsClient();

        // Deploy module beacons.
        recurringPaymentManagerBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_PR_RecurringPaymentsClient.majorVersion,
            address(recurringPaymentManagerImpl),
            metadata_PR_RecurringPaymentsClient.minorVersion,
            metadata_PR_RecurringPaymentsClient.patchVersion
        );

        // Register modules at moduleFactory.
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_PR_RecurringPaymentsClient,
            CP_IBeacon(recurringPaymentManagerBeacon)
        );
    }

    // PR_BountyClient

    PR_BountyClient bountyManagerImpl;

    CP_Beacon bountyManagerBeacon;
    /*
     CP_ICoordinatorFactory.ModuleConfig bountyManagerFactoryConfig =
    CP_ICoordinatorFactory.ModuleConfig(
        metadata_PR_BountyClient,
        bytes(""),
        abi.encode(true, EMPTY_DEPENDENCY_LIST)
    );
    */

    function setUpBountyClient() internal {
        // Deploy module implementations.
        bountyManagerImpl = new PR_BountyClient();

        // Deploy module beacons.
        bountyManagerBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_PR_BountyClient.majorVersion,
            address(bountyManagerImpl),
            metadata_PR_BountyClient.minorVersion,
            metadata_PR_BountyClient.patchVersion
        );

        // Register modules at moduleFactory.
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_PR_BountyClient, CP_IBeacon(bountyManagerBeacon)
        );
    }

    // PR_PaymentRouterClient
    PR_PaymentRouterClient paymentRouterImpl;

    CP_Beacon paymentRouterBeacon;

    /*
     CP_ICoordinatorFactory.ModuleConfig paymentRouterFactoryConfig =
    CP_ICoordinatorFactory.ModuleConfig(
        metadata_PR_PaymentRouterClient,
        bytes(""),
        HAS_NO_DEPENDENCIES, EMPTY_DEPENDENCY_LIST)
    );
    */

    function setUpPaymentRouter() internal {
        // Deploy module implementations.
        paymentRouterImpl = new PR_PaymentRouterClient();

        // Deploy module beacons.
        paymentRouterBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_PR_PaymentRouterClient.majorVersion,
            address(paymentRouterImpl),
            metadata_PR_PaymentRouterClient.minorVersion,
            metadata_PR_PaymentRouterClient.patchVersion
        );

        // Register modules at moduleFactory.
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_PR_PaymentRouterClient, CP_IBeacon(paymentRouterBeacon)
        );
    }

    // PR_StakingClient

    PR_StakingClient PR_StakingClientImpl;

    CP_Beacon PR_StakingClientBeacon;

    /*
     CP_ICoordinatorFactory.ModuleConfig PR_StakingClientFactoryConfig =
    CP_ICoordinatorFactory.ModuleConfig(
        metadata_PR_StakingClient,
        bytes(address(stakingToken))
    );
    */

    function setUpPR_StakingClient() internal {
        // Deploy module implementations.
        PR_StakingClientImpl = new PR_StakingClient();

        // Deploy module beacons.
        PR_StakingClientBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_PR_StakingClient.majorVersion,
            address(PR_StakingClientImpl),
            metadata_PR_StakingClient.minorVersion,
            metadata_PR_StakingClient.patchVersion
        );

        // Register modules at moduleFactory.
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_PR_StakingClient, CP_IBeacon(PR_StakingClientBeacon)
        );
    }

    // PR_KPIRewarderClient

    PR_KPIRewarderClient PR_KPIRewarderClientImpl;

    CP_Beacon PR_KPIRewarderClientBeacon;

    /*
     CP_ICoordinatorFactory.ModuleConfig PR_KPIRewarderClientFactoryConfig =
    CP_ICoordinatorFactory.ModuleConfig(
        metadata_PR_KPIRewarderClient,
        abi.encode(address(stakingToken), address(oracleBondToken), address(OptimisticOracleV3Address), uint64(assertionLiveness) )
    );
    */

    function setUpPR_KPIRewarderClient() internal {
        // Deploy module implementations.
        PR_KPIRewarderClientImpl = new PR_KPIRewarderClient();

        // Deploy module beacons.
        PR_KPIRewarderClientBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_PR_KPIRewarderClient.majorVersion,
            address(PR_KPIRewarderClientImpl),
            metadata_PR_KPIRewarderClient.minorVersion,
            metadata_PR_KPIRewarderClient.patchVersion
        );

        // Register modules at moduleFactory.
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_PR_KPIRewarderClient,
            CP_IBeacon(PR_KPIRewarderClientBeacon)
        );
    }

    // WF_KPIRewarder

    WF_KPIRewarder kpiRewarderFactoryImpl;

    CP_Beacon kpiRewarderFactoryBeacon;

    /*
    // Example Config:
    CP_ICoordinatorFactory.ModuleConfig kpiRewarderFactoryConfig =
    CP_ICoordinatorFactory.ModuleConfig(
        metadata_WF_KPIRewarder,
        abi.encode(address(orchestratorFactory))
    );
    */

    function setUpKPIRewarderFactory() internal {
        // Deploy module implementations.
        kpiRewarderFactoryImpl = new WF_KPIRewarder();

        // Deploy module beacons.
        kpiRewarderFactoryBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_WF_KPIRewarder.majorVersion,
            address(kpiRewarderFactoryImpl),
            metadata_WF_KPIRewarder.minorVersion,
            metadata_WF_KPIRewarder.patchVersion
        );
        // Register modules at moduleFactory.
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_WF_KPIRewarder, CP_IBeacon(kpiRewarderFactoryBeacon)
        );
    }

    // WF_LaunchpadRequiresStaking

    WF_LaunchpadRequiresStaking launchpadFactoryImpl;

    CP_Beacon launchpadFactoryBeacon;

    /*
    // Example Config:
    CP_ICoordinatorFactory.ModuleConfig launchpadFactoryFactoryConfig =
    CP_ICoordinatorFactory.ModuleConfig(
        metadata_WF_LaunchpadRequiresStaking,
        abi.encode(minAmount, orchestratorFactory, positionManager, launchpadToken)
    );
    */

    function setUpLaunchpadFactory() internal {
        // Deploy module implementations.
        launchpadFactoryImpl = new WF_LaunchpadRequiresStaking();

        // Deploy module beacons.
        launchpadFactoryBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_WF_LaunchpadRequiresStaking.majorVersion,
            address(launchpadFactoryImpl),
            metadata_WF_LaunchpadRequiresStaking.minorVersion,
            metadata_WF_LaunchpadRequiresStaking.patchVersion
        );

        // Register modules at moduleFactory.
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_WF_LaunchpadRequiresStaking,
            CP_IBeacon(launchpadFactoryBeacon)
        );
    }

    //--------------------------------------------------------------------------
    // VM_Hook_CLMM and optional modules (Uniswap V4 Hook workflow)

    VM_Hook_CLMM hookCLMMImpl;
    CP_Beacon hookCLMMBeacon;

    function setUpVM_Hook_CLMM() internal {
        hookCLMMImpl = new VM_Hook_CLMM();
        hookCLMMBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_VM_Hook_CLMM.majorVersion,
            address(hookCLMMImpl),
            metadata_VM_Hook_CLMM.minorVersion,
            metadata_VM_Hook_CLMM.patchVersion
        );
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_VM_Hook_CLMM, CP_IBeacon(hookCLMMBeacon)
        );
    }

    PR_V4LiquidityOperator prV4LiquidityOperatorImpl;
    CP_Beacon prV4LiquidityOperatorBeacon;

    function setUpPR_V4LiquidityOperator() internal {
        prV4LiquidityOperatorImpl = new PR_V4LiquidityOperator();
        prV4LiquidityOperatorBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_PR_V4LiquidityOperator.majorVersion,
            address(prV4LiquidityOperatorImpl),
            metadata_PR_V4LiquidityOperator.minorVersion,
            metadata_PR_V4LiquidityOperator.patchVersion
        );
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_PR_V4LiquidityOperator,
            CP_IBeacon(prV4LiquidityOperatorBeacon)
        );
    }

    PR_SlugCoverageManager prSlugCoverageManagerImpl;
    CP_Beacon prSlugCoverageManagerBeacon;

    function setUpPR_SlugCoverageManager() internal {
        prSlugCoverageManagerImpl = new PR_SlugCoverageManager();
        prSlugCoverageManagerBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_PR_SlugCoverageManager.majorVersion,
            address(prSlugCoverageManagerImpl),
            metadata_PR_SlugCoverageManager.minorVersion,
            metadata_PR_SlugCoverageManager.patchVersion
        );
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_PR_SlugCoverageManager,
            CP_IBeacon(prSlugCoverageManagerBeacon)
        );
    }

    PR_SlugCurveAmountCalculator_Quadratic prSlugCurveAmountCalculatorImpl;
    CP_Beacon prSlugCurveAmountCalculatorBeacon;

    function setUpPR_SlugCurveAmountCalculator_Quadratic() internal {
        prSlugCurveAmountCalculatorImpl =
            new PR_SlugCurveAmountCalculator_Quadratic();
        prSlugCurveAmountCalculatorBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_PR_SlugCurveAmountCalculator_Quadratic.majorVersion,
            address(prSlugCurveAmountCalculatorImpl),
            metadata_PR_SlugCurveAmountCalculator_Quadratic.minorVersion,
            metadata_PR_SlugCurveAmountCalculator_Quadratic.patchVersion
        );
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_PR_SlugCurveAmountCalculator_Quadratic,
            CP_IBeacon(prSlugCurveAmountCalculatorBeacon)
        );
    }

    PR_SlugLiquidityParametersCalculator
        prSlugLiquidityParametersCalculatorImpl;
    CP_Beacon prSlugLiquidityParametersCalculatorBeacon;

    function setUpPR_SlugLiquidityParametersCalculator() internal {
        prSlugLiquidityParametersCalculatorImpl =
            new PR_SlugLiquidityParametersCalculator();
        prSlugLiquidityParametersCalculatorBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_PR_SlugLiquidityParametersCalculator.majorVersion,
            address(prSlugLiquidityParametersCalculatorImpl),
            metadata_PR_SlugLiquidityParametersCalculator.minorVersion,
            metadata_PR_SlugLiquidityParametersCalculator.patchVersion
        );
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_PR_SlugLiquidityParametersCalculator,
            CP_IBeacon(prSlugLiquidityParametersCalculatorBeacon)
        );
    }

    PR_GraduationRangeManager prGraduationRangeManagerImpl;
    CP_Beacon prGraduationRangeManagerBeacon;

    function setUpPR_GraduationRangeManager() internal {
        prGraduationRangeManagerImpl = new PR_GraduationRangeManager();
        prGraduationRangeManagerBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_PR_GraduationRangeManager.majorVersion,
            address(prGraduationRangeManagerImpl),
            metadata_PR_GraduationRangeManager.minorVersion,
            metadata_PR_GraduationRangeManager.patchVersion
        );
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_PR_GraduationRangeManager,
            CP_IBeacon(prGraduationRangeManagerBeacon)
        );
    }

    // WF_HookClmm (Hook CLMM Workflow Factory)

    WF_HookClmm wfHookClmmImpl;
    CP_Beacon wfHookClmmBeacon;

    /*
     CP_ICoordinatorFactory.ModuleConfig wfHookClmmFactoryConfig =
        CP_ICoordinatorFactory.ModuleConfig(
            metadata_WF_HookClmm,
            abi.encode(address(orchestratorFactory))
        );
    */

    function setUpWF_HookClmm() internal {
        wfHookClmmImpl = new WF_HookClmm();
        wfHookClmmBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_WF_HookClmm.majorVersion,
            address(wfHookClmmImpl),
            metadata_WF_HookClmm.minorVersion,
            metadata_WF_HookClmm.patchVersion
        );
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_WF_HookClmm, CP_IBeacon(wfHookClmmBeacon)
        );
    }

    // WF_Bounty

    WF_Bounty bountyFactoryImpl;

    CP_Beacon bountyFactoryBeacon;

    /*
    // Example Config:
    CP_ICoordinatorFactory.ModuleConfig bountyFactoryConfig =
    CP_ICoordinatorFactory.ModuleConfig(
        metadata_WF_Bounty,
        abi.encode(address(orchestratorFactory))
    );
    */

    function setUpBountyFactory() internal {
        // Deploy module implementations.
        bountyFactoryImpl = new WF_Bounty();

        // Deploy module beacons.
        bountyFactoryBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_WF_Bounty.majorVersion,
            address(bountyFactoryImpl),
            metadata_WF_Bounty.minorVersion,
            metadata_WF_Bounty.patchVersion
        );

        // Register modules at moduleFactory.
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_WF_Bounty, CP_IBeacon(bountyFactoryBeacon)
        );
    }
    // WF_Staking

    WF_Staking stakingFactoryImpl;

    CP_Beacon stakingFactoryBeacon;

    /*
    // Example Config:
    CP_ICoordinatorFactory.ModuleConfig stakingFactoryConfig =
    CP_ICoordinatorFactory.ModuleConfig(
        metadata_WF_Staking,
        abi.encode(address(orchestratorFactory))
    );
    */

    function setUpStakingFactory() internal {
        // Deploy module implementations.
        stakingFactoryImpl = new WF_Staking();

        // Deploy module beacons.
        stakingFactoryBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_WF_Staking.majorVersion,
            address(stakingFactoryImpl),
            metadata_WF_Staking.minorVersion,
            metadata_WF_Staking.patchVersion
        );

        // Register modules at moduleFactory.
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_WF_Staking, CP_IBeacon(stakingFactoryBeacon)
        );
    }

    //--------------------------------------------------------------------------
    // utils

    // AG_Voting

    AG_Voting votingRolesImpl;

    CP_Beacon votingRolesBeacon;

    /*
    address[] initialVoters =
        [makeAddr("voter1"), makeAddr("voter2"), makeAddr("voter3")];

    CP_ICoordinatorFactory.ModuleConfig votingRolesFactoryConfig =
    CP_ICoordinatorFactory.ModuleConfig(
        metadata_AG_Voting,
        abi.encode(initialVoters, 2, 3 days)
    );
    */

    function setUpVotingRoles() internal {
        // Deploy module implementations.
        votingRolesImpl = new AG_Voting();

        // Deploy module beacons.
        votingRolesBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_AG_Voting.majorVersion,
            address(votingRolesImpl),
            metadata_AG_Voting.minorVersion,
            metadata_AG_Voting.patchVersion
        );

        // Register modules at moduleFactory.
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_AG_Voting, CP_IBeacon(votingRolesBeacon)
        );
    }

    VM_MultiAssetVault multiAssetVaultImpl;

    CP_Beacon multiAssetVaultBeacon;

    function setUpMultiAssetVault() internal {
        // Deploy module implementations.
        multiAssetVaultImpl = new VM_MultiAssetVault();

        // Deploy module beacons.
        multiAssetVaultBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_VM_MultiAssetVault.majorVersion,
            address(multiAssetVaultImpl),
            metadata_VM_MultiAssetVault.minorVersion,
            metadata_VM_MultiAssetVault.patchVersion
        );

        // Register modules at moduleFactory.
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_VM_MultiAssetVault, CP_IBeacon(multiAssetVaultBeacon)
        );
    }

    VM_MultiAssetVaultRewarder multiAssetVaultRewarderImpl;

    CP_Beacon multiAssetVaultRewarderBeacon;

    function setUpMultiAssetVaultRewarder() internal {
        // Deploy module implementations.
        multiAssetVaultRewarderImpl = new VM_MultiAssetVaultRewarder();

        // Deploy module beacons.
        multiAssetVaultRewarderBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_VM_MultiAssetVaultRewarder.majorVersion,
            address(multiAssetVaultRewarderImpl),
            metadata_VM_MultiAssetVaultRewarder.minorVersion,
            metadata_VM_MultiAssetVaultRewarder.patchVersion
        );

        // Register modules at moduleFactory.
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_VM_MultiAssetVaultRewarder,
            CP_IBeacon(multiAssetVaultRewarderBeacon)
        );
    }

    PR_ProportionalRewardStakingExternal stakeWithExternalRewardImpl;

    CP_Beacon stakeWithExternalRewardBeacon;

    function setUpStakeWithExternalReward() internal {
        // Deploy module implementations.
        stakeWithExternalRewardImpl = new PR_ProportionalRewardStakingExternal();

        // Deploy module beacons.
        stakeWithExternalRewardBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_PR_ProportionalRewardStakingExternal.majorVersion,
            address(stakeWithExternalRewardImpl),
            metadata_PR_ProportionalRewardStakingExternal.minorVersion,
            metadata_PR_ProportionalRewardStakingExternal.patchVersion
        );

        // Register modules at moduleFactory.
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_PR_ProportionalRewardStakingExternal,
            CP_IBeacon(stakeWithExternalRewardBeacon)
        );
    }

    // PR_LaunchpadCoordinatorBuilder

    PR_LaunchpadCoordinatorBuilder bcConfigBuilderImpl;

    CP_Beacon bcConfigBuilderBeacon;

    function setUpBcOrchestratorBuilder() internal {
        // Deploy module implementations.
        bcConfigBuilderImpl = new PR_LaunchpadCoordinatorBuilder();

        // Deploy module beacons.
        bcConfigBuilderBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_PR_LaunchpadCoordinatorBuilder.majorVersion,
            address(bcConfigBuilderImpl),
            metadata_PR_LaunchpadCoordinatorBuilder.minorVersion,
            metadata_PR_LaunchpadCoordinatorBuilder.patchVersion
        );

        // Register modules at moduleFactory.
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_PR_LaunchpadCoordinatorBuilder,
            CP_IBeacon(bcConfigBuilderBeacon)
        );
    }

    // PR_PoolCreatorUniswap

    PR_PoolCreatorUniswap poolCreatorUniswapImpl;

    CP_Beacon poolCreatorUniswapBeacon;

    function setUpLM_PoolCreatorUniswap() internal {
        // Deploy module implementations.
        poolCreatorUniswapImpl = new PR_PoolCreatorUniswap();

        // Deploy module beacons.
        poolCreatorUniswapBeacon = new CP_Beacon(
            moduleFactory.reverter(),
            DEFAULT_BEACON_OWNER,
            metadata_PR_PoolCreatorUniswap.majorVersion,
            address(poolCreatorUniswapImpl),
            metadata_PR_PoolCreatorUniswap.minorVersion,
            metadata_PR_PoolCreatorUniswap.patchVersion
        );

        // Register modules at moduleFactory.
        vm.prank(teamMultisig);
        gov.registerMetadataInModuleFactory(
            metadata_PR_PoolCreatorUniswap, CP_IBeacon(poolCreatorUniswapBeacon)
        );
    }
}
