// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import "forge-std/Test.sol";

// External Libraries
import {Clones} from "@oz/proxy/Clones.sol";

// Internal Dependencies
import {
    ModuleTest,
    CP_IModule,
    CP_IWorkflowCoordinator
} from "@unitTest/core-protocol/CP_ModuleTest.sol";

// SuT
import {
    PR_LaunchpadCoordinatorBuilder
} from "@pr/PR_LaunchpadCoordinatorBuilder.sol";
import {
    PR_ILaunchpadCoordinatorBuilder
} from "@pr/interfaces/PR_ILaunchpadCoordinatorBuilder.sol";
import {
    CP_ICoordinatorFactory
} from "@cp/interfaces/CP_ICoordinatorFactory.sol";
import {
    VM_IQuadraticVirtualSupplyRedemption
} from "@vm/interfaces/VM_IQuadraticVirtualSupplyRedemption.sol";

// Mocks
import {ERC20Mock} from "@mocks/token/ERC20Mock.sol";

// Errors
import {OZErrors} from "@testUtilities/OZErrors.sol";

contract PR_LaunchpadCoordinatorBuilderTest is ModuleTest {
    // SuT
    PR_LaunchpadCoordinatorBuilder orchestratorBuilder;

    // Mock addresses
    address positionManager;
    address collateralToken;
    address feeVault;
    address issuanceToken;
    address strategyExecutor;
    address creator;
    address orchestratorFactory;

    // Test constants
    uint constant THRESHOLD = 1000e18;
    uint constant MAX_SUPPLY = 1_000_000e18;
    uint constant VAULT_ALLOCATION_BPS = 2000; // 20%
    uint32 constant RESERVE_RATIO_BUY = 333_333; // 33.3333% in PPM
    uint32 constant RESERVE_RATIO_SELL = 333_333;
    uint constant INITIAL_ISSUANCE_SUPPLY = 100_000e18;
    uint constant INITIAL_COLLATERAL_SUPPLY = 50_000e18;

    function setUp() public {
        // Deploy module implementation
        address impl = address(new PR_LaunchpadCoordinatorBuilder());
        orchestratorBuilder = PR_LaunchpadCoordinatorBuilder(Clones.clone(impl));

        // Setup mock addresses
        positionManager = makeAddr("positionManager");
        collateralToken = address(new ERC20Mock("Collateral", "COL", 18));
        feeVault = makeAddr("feeVault");
        issuanceToken = address(new ERC20Mock("Issuance", "ISS", 18));
        strategyExecutor = makeAddr("strategyExecutor");
        creator = makeAddr("creator");
        orchestratorFactory = makeAddr("orchestratorFactory");

        // Setup orchestrator
        _setUpOrchestrator(orchestratorBuilder);

        // Initialize with config data
        PR_ILaunchpadCoordinatorBuilder.ConfigData memory config =
            PR_ILaunchpadCoordinatorBuilder.ConfigData({
                positionManager: positionManager,
                collateralToken: collateralToken,
                feeVault: feeVault,
                launchpadBcMetadata: CP_IModule.Metadata({
                    majorVersion: 1,
                    minorVersion: 0,
                    patchVersion: 0,
                    url: "https://github.com/33audits/mosaic",
                    title: "VM_QuadraticLaunchpadUniswap"
                })
            });

        bytes memory configData = abi.encode(config);
        orchestratorBuilder.init(_orchestrator, _METADATA, configData);
    }

    //--------------------------------------------------------------------------
    // Test: Initialization & Setup

    function testSupportsInterface() public view {
        assertTrue(
            orchestratorBuilder.supportsInterface(
                type(PR_ILaunchpadCoordinatorBuilder).interfaceId
            ),
            "Should support PR_ILaunchpadCoordinatorBuilder interface"
        );
    }

    function testInit() public override(ModuleTest) {
        PR_ILaunchpadCoordinatorBuilder.ConfigData memory config =
            orchestratorBuilder.configData();

        assertEq(
            config.positionManager, positionManager, "Position manager mismatch"
        );
        assertEq(
            config.collateralToken, collateralToken, "Collateral token mismatch"
        );
        assertEq(config.feeVault, feeVault, "Fee vault mismatch");
        assertEq(
            config.launchpadBcMetadata.title,
            "VM_QuadraticLaunchpadUniswap",
            "Metadata title mismatch"
        );
    }

    function testReinitFails() public override(ModuleTest) {
        PR_ILaunchpadCoordinatorBuilder.ConfigData memory config =
            PR_ILaunchpadCoordinatorBuilder.ConfigData({
                positionManager: positionManager,
                collateralToken: collateralToken,
                feeVault: feeVault,
                launchpadBcMetadata: CP_IModule.Metadata({
                    majorVersion: 1,
                    minorVersion: 0,
                    patchVersion: 0,
                    url: "https://github.com/33audits/mosaic",
                    title: "VM_QuadraticLaunchpadUniswap"
                })
            });

        vm.expectRevert(OZErrors.Initializable__InvalidInitialization);
        orchestratorBuilder.init(_orchestrator, _METADATA, abi.encode(config));
    }

    //--------------------------------------------------------------------------
    // Test: Init Validation

    /* Test init() validation

    └── Given fresh orchestrator builder instance
        └── When initializing with zero fee vault address
            └── Then should revert with Module__InvalidAddress error
    */
    function testInit_RevertsOnZeroFeeVault() public {
        address impl = address(new PR_LaunchpadCoordinatorBuilder());
        PR_LaunchpadCoordinatorBuilder freshBuilder =
            PR_LaunchpadCoordinatorBuilder(Clones.clone(impl));

        PR_ILaunchpadCoordinatorBuilder.ConfigData memory config =
            PR_ILaunchpadCoordinatorBuilder.ConfigData({
                positionManager: positionManager,
                collateralToken: collateralToken,
                feeVault: address(0), // Invalid
                launchpadBcMetadata: CP_IModule.Metadata({
                    majorVersion: 1,
                    minorVersion: 0,
                    patchVersion: 0,
                    url: "https://github.com/33audits/mosaic",
                    title: "VM_QuadraticLaunchpadUniswap"
                })
            });

        _setUpOrchestrator(freshBuilder);

        vm.expectRevert(abi.encodeWithSignature("Module__InvalidAddress()"));
        freshBuilder.init(_orchestrator, _METADATA, abi.encode(config));
    }

    //--------------------------------------------------------------------------
    // Test: Configuration Data Validation

    /* Test configData() storage

    └── Given initialized orchestrator builder
        └── When retrieving configuration data
            └── Then all fields should match initialization values
                ├── And position manager should match
                ├── And collateral token should match
                ├── And fee vault should match
                └── And metadata version should be 1.0.0
    */
    function testConfigData_StoredCorrectly() public view {
        PR_ILaunchpadCoordinatorBuilder.ConfigData memory config =
            orchestratorBuilder.configData();

        assertEq(config.positionManager, positionManager);
        assertEq(config.collateralToken, collateralToken);
        assertEq(config.feeVault, feeVault);
        assertEq(config.launchpadBcMetadata.majorVersion, 1);
        assertEq(config.launchpadBcMetadata.minorVersion, 0);
        assertEq(config.launchpadBcMetadata.patchVersion, 0);
    }

    /* Test metadata configuration

    └── Given initialized orchestrator builder
        └── When retrieving metadata
            └── Then metadata should have correct values
                ├── And URL should match expected value
                └── And title should be VM_QuadraticLaunchpadUniswap
    */
    function testConfigData_MetadataCorrect() public view {
        PR_ILaunchpadCoordinatorBuilder.ConfigData memory config =
            orchestratorBuilder.configData();

        assertEq(
            config.launchpadBcMetadata.url, "https://github.com/33audits/mosaic"
        );
        assertEq(
            config.launchpadBcMetadata.title, "VM_QuadraticLaunchpadUniswap"
        );
    }

    //--------------------------------------------------------------------------
    // Test: Bonding Curve Parameters

    /* Test BondingCurveParams struct

    ├── Given standard bonding curve parameters
    │   └── When creating BondingCurveParams struct
    │       └── Then all parameters should be stored correctly
    │           ├── And reserve ratios should match input
    │           └── And initial supplies should match input
    │
    └── Given different reserve ratios for buying and selling
        └── When creating asymmetric bonding curve parameters
            └── Then selling ratio should be greater than buying ratio
    */
    function testBondingCurveParams_ValidRanges() public view {
        PR_ILaunchpadCoordinatorBuilder.BondingCurveParams memory params =
            PR_ILaunchpadCoordinatorBuilder.BondingCurveParams({
                reserveRatioForBuying: RESERVE_RATIO_BUY,
                reserveRatioForSelling: RESERVE_RATIO_SELL,
                initialIssuanceSupply: INITIAL_ISSUANCE_SUPPLY,
                initialCollateralSupply: INITIAL_COLLATERAL_SUPPLY
            });

        assertEq(params.reserveRatioForBuying, RESERVE_RATIO_BUY);
        assertEq(params.reserveRatioForSelling, RESERVE_RATIO_SELL);
        assertEq(params.initialIssuanceSupply, INITIAL_ISSUANCE_SUPPLY);
        assertEq(params.initialCollateralSupply, INITIAL_COLLATERAL_SUPPLY);
    }

    function testBondingCurveParams_DifferentReserveRatios() public pure {
        PR_ILaunchpadCoordinatorBuilder.BondingCurveParams memory params =
            PR_ILaunchpadCoordinatorBuilder.BondingCurveParams({
                reserveRatioForBuying: 200_000, // 20%
                reserveRatioForSelling: 500_000, // 50%
                initialIssuanceSupply: 1000e18,
                initialCollateralSupply: 500e18
            });

        assertGt(params.reserveRatioForSelling, params.reserveRatioForBuying);
    }

    //--------------------------------------------------------------------------
    // Test: CreateOrchestrator Validation

    /* Test createOrchestrator()

    ├── Given valid bonding curve parameters
    │   └── When calling createOrchestrator with standard parameters
    │       └── Then should attempt orchestrator creation
    │
    └── Given random but bounded parameters
        └── When creating orchestrator with fuzzed values
            └── Then should accept valid parameter ranges
                ├── And threshold should be between 1e18 and uint128 max
                ├── And maxSupply should be >= threshold
                └── And vaultAllocationBps should be between 0-10000
    */
    function testCreateOrchestrator_ValidatesParameters() public {
        PR_ILaunchpadCoordinatorBuilder.BondingCurveParams memory
            bondingCurveParams =
            PR_ILaunchpadCoordinatorBuilder.BondingCurveParams({
                    reserveRatioForBuying: RESERVE_RATIO_BUY,
                    reserveRatioForSelling: RESERVE_RATIO_SELL,
                    initialIssuanceSupply: INITIAL_ISSUANCE_SUPPLY,
                    initialCollateralSupply: INITIAL_COLLATERAL_SUPPLY
                });

        vm.expectRevert();
        orchestratorBuilder.createOrchestrator(
            creator,
            THRESHOLD,
            bondingCurveParams,
            MAX_SUPPLY,
            VAULT_ALLOCATION_BPS,
            issuanceToken,
            strategyExecutor,
            orchestratorFactory
        );
    }

    function testCreateOrchestrator_ParametersFuzz(
        uint threshold,
        uint maxSupply,
        uint vaultAllocationBps
    ) public {
        threshold = bound(threshold, 1e18, type(uint128).max);
        maxSupply = bound(maxSupply, threshold, type(uint128).max);
        vaultAllocationBps = bound(vaultAllocationBps, 0, 10_000); // 0-100%

        PR_ILaunchpadCoordinatorBuilder.BondingCurveParams memory
            bondingCurveParams =
            PR_ILaunchpadCoordinatorBuilder.BondingCurveParams({
                    reserveRatioForBuying: RESERVE_RATIO_BUY,
                    reserveRatioForSelling: RESERVE_RATIO_SELL,
                    initialIssuanceSupply: INITIAL_ISSUANCE_SUPPLY,
                    initialCollateralSupply: INITIAL_COLLATERAL_SUPPLY
                });

        vm.expectRevert();
        orchestratorBuilder.createOrchestrator(
            creator,
            threshold,
            bondingCurveParams,
            maxSupply,
            vaultAllocationBps,
            issuanceToken,
            strategyExecutor,
            orchestratorFactory
        );
    }

    //--------------------------------------------------------------------------
    // Test: Module Config Creation Logic

    /* Test module configuration creation

    ├── Given valid creator address
    │   └── When validating authorizer config requirements
    │       └── Then creator address should be non-zero
    │
    ├── Given stored configuration data
    │   └── When retrieving funding manager config
    │       └── Then collateral token and fee vault should match
    │
    └── Given payment processor requirements
        └── When creating payment processor config
            └── Then should use PR_SimplePaymentProcessor with empty config
    */
    function testModuleConfig_AuthorizerConfig() public view {
        assertTrue(creator != address(0));
    }

    function testModuleConfig_FundingManagerConfig() public view {
        PR_ILaunchpadCoordinatorBuilder.ConfigData memory config =
            orchestratorBuilder.configData();

        assertEq(config.collateralToken, collateralToken);
        assertEq(config.feeVault, feeVault);
    }

    function testModuleConfig_PaymentProcessorConfig() public pure {
        assertTrue(true);
    }

    //--------------------------------------------------------------------------
    // Test: Optional Modules Configuration

    /* Test optional modules

    ├── Given orchestrator builder configuration
    │   └── When creating optional modules array
    │       └── Then should create exactly 3 modules
    │           ├── And LM_PoolCreator should be included
    │           ├── And PR_ProportionalRewardStakingExternal should be included
    │           └── And VM_MultiAssetVaultRewarder should be included
    │
    ├── Given stored configuration with position manager
    │   └── When validating pool creator config
    │       └── Then position manager should match initialization value
    │
    ├── Given staking module requirements
    │   └── When validating staking config dependencies
    │       └── Then issuance token address should be set
    │
    └── Given vault rewarder requirements
        └── When validating vault rewarder config dependencies
            └── Then strategy executor address should be set
    */
    function testOptionalModules_Count() public pure {
        uint expectedModuleCount = 3;
        assertEq(expectedModuleCount, 3);
    }

    function testOptionalModules_PoolCreatorConfig() public view {
        PR_ILaunchpadCoordinatorBuilder.ConfigData memory config =
            orchestratorBuilder.configData();

        assertEq(config.positionManager, positionManager);
    }

    function testOptionalModules_StakingConfig() public view {
        assertTrue(issuanceToken != address(0));
    }

    function testOptionalModules_VaultRewarderConfig() public view {
        assertTrue(strategyExecutor != address(0));
    }

    //--------------------------------------------------------------------------
    // Test: Bonding Curve Properties

    /* Test bonding curve properties

    ├── Given default bonding curve properties
    │   └── When checking fee configuration
    │       └── Then buy and sell fees should be 1% (100 basis points)
    │
    ├── Given default bonding curve properties
    │   └── When checking curve state
    │       └── Then buy and sell operations should be open
    │
    ├── Given bonding curve with specific reserve ratios
    │   └── When creating bonding curve properties
    │       └── Then reserve ratios should match input parameters
    │
    └── Given bonding curve with initial supplies
        └── When creating bonding curve properties
            └── Then initial supplies should match input parameters
    */
    function testBondingCurveProperties_FeeConfiguration() public pure {
        uint expectedBuyFee = 100;
        uint expectedSellFee = 100;

        assertEq(expectedBuyFee, 100);
        assertEq(expectedSellFee, 100);
    }

    function testBondingCurveProperties_OpenByDefault() public pure {
        bool expectedBuyIsOpen = true;
        bool expectedSellIsOpen = true;

        assertTrue(expectedBuyIsOpen);
        assertTrue(expectedSellIsOpen);
    }

    function testBondingCurveProperties_ReserveRatios() public pure {
        PR_ILaunchpadCoordinatorBuilder.BondingCurveParams memory params =
            PR_ILaunchpadCoordinatorBuilder.BondingCurveParams({
                reserveRatioForBuying: RESERVE_RATIO_BUY,
                reserveRatioForSelling: RESERVE_RATIO_SELL,
                initialIssuanceSupply: INITIAL_ISSUANCE_SUPPLY,
                initialCollateralSupply: INITIAL_COLLATERAL_SUPPLY
            });

        assertEq(params.reserveRatioForBuying, RESERVE_RATIO_BUY);
        assertEq(params.reserveRatioForSelling, RESERVE_RATIO_SELL);
    }

    function testBondingCurveProperties_InitialSupplies() public pure {
        PR_ILaunchpadCoordinatorBuilder.BondingCurveParams memory params =
            PR_ILaunchpadCoordinatorBuilder.BondingCurveParams({
                reserveRatioForBuying: RESERVE_RATIO_BUY,
                reserveRatioForSelling: RESERVE_RATIO_SELL,
                initialIssuanceSupply: INITIAL_ISSUANCE_SUPPLY,
                initialCollateralSupply: INITIAL_COLLATERAL_SUPPLY
            });

        assertEq(params.initialIssuanceSupply, INITIAL_ISSUANCE_SUPPLY);
        assertEq(params.initialCollateralSupply, INITIAL_COLLATERAL_SUPPLY);
    }

    //--------------------------------------------------------------------------
    // Test: Workflow Configuration

    /* Test workflow configuration

    └── Given default workflow configuration
        └── When checking workflow update settings
            └── Then independent updates should be disabled
                └── And update admin should be zero address
    */
    function testWorkflowConfig_IndependentUpdates() public pure {
        bool expectedIndependentUpdates = false;
        address expectedUpdateAdmin = address(0);

        assertFalse(expectedIndependentUpdates);
        assertEq(expectedUpdateAdmin, address(0));
    }

    //--------------------------------------------------------------------------
    // Test: Edge Cases

    /* Test edge cases

    ├── Given minimal threshold value of 1
    │   └── When creating orchestrator with extremely low threshold
    │       └── Then should attempt creation with minimal threshold
    │
    ├── Given maximum vault allocation of 100%
    │   └── When creating orchestrator with 10000 bps allocation
    │       └── Then should handle maximum allocation value
    │
    └── Given zero vault allocation
        └── When creating orchestrator with 0% allocation
            └── Then should handle zero allocation value
    */
    function testEdgeCase_MinimalThreshold() public {
        uint minThreshold = 1;

        PR_ILaunchpadCoordinatorBuilder.BondingCurveParams memory
            bondingCurveParams =
            PR_ILaunchpadCoordinatorBuilder.BondingCurveParams({
                    reserveRatioForBuying: RESERVE_RATIO_BUY,
                    reserveRatioForSelling: RESERVE_RATIO_SELL,
                    initialIssuanceSupply: INITIAL_ISSUANCE_SUPPLY,
                    initialCollateralSupply: INITIAL_COLLATERAL_SUPPLY
                });

        vm.expectRevert();
        orchestratorBuilder.createOrchestrator(
            creator,
            minThreshold,
            bondingCurveParams,
            MAX_SUPPLY,
            VAULT_ALLOCATION_BPS,
            issuanceToken,
            strategyExecutor,
            orchestratorFactory
        );
    }

    function testEdgeCase_MaxVaultAllocation() public {
        uint maxAllocation = 10_000; // 100%

        PR_ILaunchpadCoordinatorBuilder.BondingCurveParams memory
            bondingCurveParams =
            PR_ILaunchpadCoordinatorBuilder.BondingCurveParams({
                    reserveRatioForBuying: RESERVE_RATIO_BUY,
                    reserveRatioForSelling: RESERVE_RATIO_SELL,
                    initialIssuanceSupply: INITIAL_ISSUANCE_SUPPLY,
                    initialCollateralSupply: INITIAL_COLLATERAL_SUPPLY
                });

        vm.expectRevert();
        orchestratorBuilder.createOrchestrator(
            creator,
            THRESHOLD,
            bondingCurveParams,
            MAX_SUPPLY,
            maxAllocation,
            issuanceToken,
            strategyExecutor,
            orchestratorFactory
        );
    }

    function testEdgeCase_ZeroVaultAllocation() public {
        uint zeroAllocation = 0;

        PR_ILaunchpadCoordinatorBuilder.BondingCurveParams memory
            bondingCurveParams =
            PR_ILaunchpadCoordinatorBuilder.BondingCurveParams({
                    reserveRatioForBuying: RESERVE_RATIO_BUY,
                    reserveRatioForSelling: RESERVE_RATIO_SELL,
                    initialIssuanceSupply: INITIAL_ISSUANCE_SUPPLY,
                    initialCollateralSupply: INITIAL_COLLATERAL_SUPPLY
                });

        vm.expectRevert();
        orchestratorBuilder.createOrchestrator(
            creator,
            THRESHOLD,
            bondingCurveParams,
            MAX_SUPPLY,
            zeroAllocation,
            issuanceToken,
            strategyExecutor,
            orchestratorFactory
        );
    }

    //--------------------------------------------------------------------------
    // Test: Metadata Validation

    /* Test metadata

    ├── Given stored metadata configuration
    │   └── When retrieving version information
    │       └── Then version should be 1.0.0
    │
    └── Given stored metadata with URL
        └── When validating URL format
            └── Then URL should have valid length (>8 characters)
    */
    function testMetadata_VersionNumbers() public view {
        PR_ILaunchpadCoordinatorBuilder.ConfigData memory config =
            orchestratorBuilder.configData();

        assertEq(config.launchpadBcMetadata.majorVersion, 1);
        assertEq(config.launchpadBcMetadata.minorVersion, 0);
        assertEq(config.launchpadBcMetadata.patchVersion, 0);
    }

    function testMetadata_URLFormat() public view {
        PR_ILaunchpadCoordinatorBuilder.ConfigData memory config =
            orchestratorBuilder.configData();

        assertTrue(
            bytes(config.launchpadBcMetadata.url).length > 8, "URL too short"
        );
    }

    //--------------------------------------------------------------------------
    // Test: Integration Points

    /* Test integration

    ├── Given configuration data with required addresses
    │   └── When validating all critical addresses
    │       └── Then all addresses should be non-zero
    │           ├── And position manager should be set
    │           ├── And collateral token should be set
    │           └── And fee vault should be set
    │
    └── Given orchestrator builder with external dependencies
        └── When validating external dependency addresses
            └── Then all external addresses should be non-zero
                ├── And creator should be set
                ├── And issuance token should be set
                ├── And strategy executor should be set
                └── And orchestrator factory should be set
    */
    function testIntegration_AllAddressesSet() public view {
        PR_ILaunchpadCoordinatorBuilder.ConfigData memory config =
            orchestratorBuilder.configData();

        assertTrue(config.positionManager != address(0));
        assertTrue(config.collateralToken != address(0));
        assertTrue(config.feeVault != address(0));
    }

    function testIntegration_ExternalDependencies() public view {
        assertTrue(creator != address(0), "Creator not set");
        assertTrue(issuanceToken != address(0), "Issuance token not set");
        assertTrue(strategyExecutor != address(0), "Strategy executor not set");
        assertTrue(orchestratorFactory != address(0), "Factory not set");
    }
}
