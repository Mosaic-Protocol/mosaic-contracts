// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import "forge-std/console.sol";

// Mocks
import {ERC20Mock} from "@mocks/token/ERC20Mock.sol";
import {
    PR_PoolFactoryMock
} from "@mocks/payments-and-rewards/PR_PoolFactoryMock.sol";
import {
    PR_PositionManagerUniswapMock
} from "@mocks/payments-and-rewards/PR_PositionManagerUniswapMock.sol";
import {
    PR_PoolCreator_Mock
} from "@mocks/payments-and-rewards/PR_PoolCreator_Mock.sol";
import {PR_IPoolCreator} from "@pr/interfaces/PR_IPoolCreator.sol";

// SuT
import {VM_IVaultManager} from "@vm/interfaces/VM_IVaultManager.sol";
import {
    VM_IQuadraticVirtualSupplyRedemption
} from "@vm/interfaces/VM_IQuadraticVirtualSupplyRedemption.sol";
import {
    VM_QuadraticLaunchpad_Exposed
} from "@mocks/vault-management/VM_QuadraticLaunchpad_Exposed.sol";

// Internal Dependencies
import {
    ModuleTest,
    CP_IModule,
    CP_IWorkflowCoordinator
} from "@unitTest/core-protocol/CP_ModuleTest.sol";
import {B_QuadraticFormula} from "@base/B_QuadraticFormula.sol";
import {T_Issuance} from "@token/T_Issuance.sol";
import {
    VM_IQuadraticLaunchpad
} from "@vm/interfaces/VM_IQuadraticLaunchpad.sol";

// Errors
import {OZErrors} from "@testUtilities/OZErrors.sol";

// External Libraries
import {Clones} from "@oz/proxy/Clones.sol";
import {Strings} from "@oz/utils/Strings.sol";
import {IERC20} from "@oz/token/ERC20/IERC20.sol";

/**
 * @title VM_QuadraticLaunchpad Test Suite
 * @notice Comprehensive test file for VM_QuadraticLaunchpad base contract
 * @dev Tests focus on base launchpad functionality:
 *      - Initialization and validation
 *      - buyFor() with threshold triggering
 *      - thresholdReached() internal logic
 *      - Pool creation logic
 *      - Price calculations
 *      - Dependency management
 *      - View functions
 *      - Edge cases and error conditions
 */
contract VM_QuadraticLaunchpadTest is ModuleTest {
    // -------------------------------------------------------------------------
    // Test Setup

    // SuT
    VM_QuadraticLaunchpad_Exposed launchpadBondingCurve;

    // Mocks
    PR_PoolFactoryMock poolFactory;
    PR_PositionManagerUniswapMock positionManager;
    B_QuadraticFormula quadraticFormula;
    T_Issuance issuanceToken;
    PR_PoolCreator_Mock poolCreator;

    // Test parameters
    string private constant NAME = "Launchpad Bonding Curve Token";
    string private constant SYMBOL = "LBC";
    uint8 private constant DECIMALS = 18;
    uint private constant MAX_SUPPLY = 10_000_000 * 1e18;
    uint private constant THRESHOLD = 10_000 * 1e18;
    uint private constant VAULT_ALLOCATION_BPS = 5000; // 50%
    uint private constant INITIAL_ISSUANCE_SUPPLY = 1_000_000 * 1e18;
    uint private constant INITIAL_COLLATERAL_SUPPLY = 100_000 * 1e18;
    uint32 private constant RESERVE_RATIO_BUYING = 500_000; // 50%
    uint32 private constant RESERVE_RATIO_SELLING = 500_000; // 50%
    uint private constant BUY_FEE = 100; // 1%
    uint private constant SELL_FEE = 100; // 1%
    bool private constant BUY_IS_OPEN = true;
    bool private constant SELL_IS_OPEN = true;

    // Addresses
    address vault = makeAddr("vault");
    address buyer = makeAddr("buyer");
    address feeVault = makeAddr("feeVault");

    // -------------------------------------------------------------------------
    // Setup

    function setUp() public {
        // Deploy mocks
        poolFactory = new PR_PoolFactoryMock();
        positionManager =
            new PR_PositionManagerUniswapMock(address(poolFactory));
        quadraticFormula = new B_QuadraticFormula();
        issuanceToken = new T_Issuance(NAME, SYMBOL, DECIMALS, MAX_SUPPLY);
        issuanceToken.setMinter(address(this), true);

        // Deploy SuT
        address impl = address(new VM_QuadraticLaunchpad_Exposed());
        launchpadBondingCurve =
            VM_QuadraticLaunchpad_Exposed(Clones.clone(impl));

        _setUpOrchestrator(launchpadBondingCurve);

        // Set up bonding curve properties
        VM_IQuadraticVirtualSupplyRedemption.BondingCurveProperties memory
            bondingCurveProperties =
            VM_IQuadraticVirtualSupplyRedemption.BondingCurveProperties({
                    formula: address(quadraticFormula),
                    initialIssuanceSupply: INITIAL_ISSUANCE_SUPPLY,
                    initialCollateralSupply: INITIAL_COLLATERAL_SUPPLY,
                    reserveRatioForBuying: RESERVE_RATIO_BUYING,
                    reserveRatioForSelling: RESERVE_RATIO_SELLING,
                    buyFee: BUY_FEE,
                    sellFee: SELL_FEE,
                    buyIsOpen: BUY_IS_OPEN,
                    sellIsOpen: SELL_IS_OPEN
                });

        // Init Module
        bytes memory configData = abi.encode(
            address(issuanceToken),
            address(_token),
            feeVault,
            THRESHOLD,
            MAX_SUPPLY,
            VAULT_ALLOCATION_BPS,
            bondingCurveProperties,
            vault
        );

        launchpadBondingCurve.init(_orchestrator, _METADATA, configData);

        // Deploy and setup LM_PoolCreator
        address poolCreatorImpl = address(new PR_PoolCreator_Mock());
        poolCreator = PR_PoolCreator_Mock(Clones.clone(poolCreatorImpl));
        poolCreator.init(
            _orchestrator, _METADATA, abi.encode(address(positionManager))
        );
        _addLogicModuleToOrchestrator(address(poolCreator));

        // Set issuance token as minter in pool creator
        issuanceToken.setMinter(address(poolCreator), true);

        // Supply dependencies
        address[] memory dependencies = new address[](2);
        dependencies[0] = address(poolCreator);
        dependencies[1] = vault;
        launchpadBondingCurve.supplyDependencies(dependencies);

        // Set this contract as issuance token minter
        issuanceToken.setMinter(address(launchpadBondingCurve), true);
    }

    // =========================================================================
    // REQUIRED MODULETEST OVERRIDES
    // =========================================================================

    /* REQUIRED MODULETEST OVERRIDES

    These tests fulfill the abstract test requirements from ModuleTest:

    ├── testInit()
    │   └── Verifies contract initializes with correct configuration values
    │
    └── testReinitFails()
        └── Verifies contract cannot be reinitialized after initial setup
    */

    function testInit() public override(ModuleTest) {
        assertEq(address(launchpadBondingCurve.token()), address(_token));
        assertEq(launchpadBondingCurve.threshold(), THRESHOLD);
        assertEq(launchpadBondingCurve.vault(), vault);
        assertEq(launchpadBondingCurve.feeVault(), feeVault);
    }

    function testReinitFails() public override(ModuleTest) {
        VM_IQuadraticVirtualSupplyRedemption.BondingCurveProperties memory
            bondingCurveProperties =
            VM_IQuadraticVirtualSupplyRedemption.BondingCurveProperties({
                    formula: address(quadraticFormula),
                    initialIssuanceSupply: INITIAL_ISSUANCE_SUPPLY,
                    initialCollateralSupply: INITIAL_COLLATERAL_SUPPLY,
                    reserveRatioForBuying: RESERVE_RATIO_BUYING,
                    reserveRatioForSelling: RESERVE_RATIO_SELLING,
                    buyFee: BUY_FEE,
                    sellFee: SELL_FEE,
                    buyIsOpen: BUY_IS_OPEN,
                    sellIsOpen: SELL_IS_OPEN
                });

        bytes memory configData = abi.encode(
            address(issuanceToken),
            address(_token),
            feeVault,
            THRESHOLD,
            MAX_SUPPLY,
            VAULT_ALLOCATION_BPS,
            bondingCurveProperties,
            vault
        );

        vm.expectRevert(OZErrors.Initializable__InvalidInitialization);
        launchpadBondingCurve.init(_orchestrator, _METADATA, configData);
    }

    // =========================================================================
    // INITIALIZATION TESTS
    // =========================================================================

    /* INITIALIZATION TESTS

    These tests verify all initialization validation rules and state setup:

    ├── testInit_RevertsIfThresholdTooLow
    │   └── Threshold must be >= 2000
    │
    ├── testInit_RevertsIfVaultAllocationTooHigh
    │   └── Vault allocation must be <= 10000 basis points (100%)
    │
    ├── testInit_RevertsIfMaxIssuanceSupplyZero
    │   └── Max issuance supply cannot be zero
    │
    ├── testInit_RevertsIfMaxIssuanceSupplyTooLarge
    │   └── Max issuance supply must be <= uint128.max
    │
    ├── testInit_RevertsIfFeeVaultZeroAddress
    │   └── Fee vault address cannot be zero
    │
    ├── testInit_AllowsVaultAsZeroAddress
    │   └── Vault can be zero (set later via dependencies)
    │
    └── testInit_SetsCorrectInitialState
        └── All configuration values are correctly set
    */

    function testInit_RevertsIfThresholdTooLow() public {
        // Deploy a new instance
        address impl = address(new VM_QuadraticLaunchpad_Exposed());
        VM_QuadraticLaunchpad_Exposed newLaunchpad =
            VM_QuadraticLaunchpad_Exposed(Clones.clone(impl));

        _setUpOrchestrator(newLaunchpad);

        VM_IQuadraticVirtualSupplyRedemption.BondingCurveProperties memory
            bondingCurveProperties =
            VM_IQuadraticVirtualSupplyRedemption.BondingCurveProperties({
                    formula: address(quadraticFormula),
                    initialIssuanceSupply: INITIAL_ISSUANCE_SUPPLY,
                    initialCollateralSupply: INITIAL_COLLATERAL_SUPPLY,
                    reserveRatioForBuying: RESERVE_RATIO_BUYING,
                    reserveRatioForSelling: RESERVE_RATIO_SELLING,
                    buyFee: BUY_FEE,
                    sellFee: SELL_FEE,
                    buyIsOpen: BUY_IS_OPEN,
                    sellIsOpen: SELL_IS_OPEN
                });

        // Use threshold below minimum (2000)
        bytes memory configData = abi.encode(
            address(issuanceToken),
            address(_token),
            feeVault,
            1999, // Below minimum
            MAX_SUPPLY,
            VAULT_ALLOCATION_BPS,
            bondingCurveProperties,
            vault
        );

        vm.expectRevert(
            VM_IQuadraticLaunchpad.FM_BC_Bancor_Launchpad__InvalidThreshold
                .selector
        );
        newLaunchpad.init(_orchestrator, _METADATA, configData);
    }

    function testInit_RevertsIfVaultAllocationTooHigh() public {
        address impl = address(new VM_QuadraticLaunchpad_Exposed());
        VM_QuadraticLaunchpad_Exposed newLaunchpad =
            VM_QuadraticLaunchpad_Exposed(Clones.clone(impl));

        _setUpOrchestrator(newLaunchpad);

        VM_IQuadraticVirtualSupplyRedemption.BondingCurveProperties memory
            bondingCurveProperties =
            VM_IQuadraticVirtualSupplyRedemption.BondingCurveProperties({
                    formula: address(quadraticFormula),
                    initialIssuanceSupply: INITIAL_ISSUANCE_SUPPLY,
                    initialCollateralSupply: INITIAL_COLLATERAL_SUPPLY,
                    reserveRatioForBuying: RESERVE_RATIO_BUYING,
                    reserveRatioForSelling: RESERVE_RATIO_SELLING,
                    buyFee: BUY_FEE,
                    sellFee: SELL_FEE,
                    buyIsOpen: BUY_IS_OPEN,
                    sellIsOpen: SELL_IS_OPEN
                });

        // Use vault allocation above maximum (10000)
        bytes memory configData = abi.encode(
            address(issuanceToken),
            address(_token),
            feeVault,
            THRESHOLD,
            MAX_SUPPLY,
            10_001, // Above maximum
            bondingCurveProperties,
            vault
        );

        vm.expectRevert(
            VM_IQuadraticLaunchpad.FM_BC_Bancor_Launchpad__InvalidVaultAllocation
                .selector
        );
        newLaunchpad.init(_orchestrator, _METADATA, configData);
    }

    function testInit_RevertsIfMaxIssuanceSupplyZero() public {
        address impl = address(new VM_QuadraticLaunchpad_Exposed());
        VM_QuadraticLaunchpad_Exposed newLaunchpad =
            VM_QuadraticLaunchpad_Exposed(Clones.clone(impl));

        _setUpOrchestrator(newLaunchpad);

        VM_IQuadraticVirtualSupplyRedemption.BondingCurveProperties memory
            bondingCurveProperties =
            VM_IQuadraticVirtualSupplyRedemption.BondingCurveProperties({
                    formula: address(quadraticFormula),
                    initialIssuanceSupply: INITIAL_ISSUANCE_SUPPLY,
                    initialCollateralSupply: INITIAL_COLLATERAL_SUPPLY,
                    reserveRatioForBuying: RESERVE_RATIO_BUYING,
                    reserveRatioForSelling: RESERVE_RATIO_SELLING,
                    buyFee: BUY_FEE,
                    sellFee: SELL_FEE,
                    buyIsOpen: BUY_IS_OPEN,
                    sellIsOpen: SELL_IS_OPEN
                });

        bytes memory configData = abi.encode(
            address(issuanceToken),
            address(_token),
            feeVault,
            THRESHOLD,
            0, // Zero max supply
            VAULT_ALLOCATION_BPS,
            bondingCurveProperties,
            vault
        );

        vm.expectRevert(
            VM_IQuadraticLaunchpad.FM_BC_Bancor_Launchpad__InvalidMaxIssuanceSupply
                .selector
        );
        newLaunchpad.init(_orchestrator, _METADATA, configData);
    }

    function testInit_RevertsIfMaxIssuanceSupplyTooLarge() public {
        address impl = address(new VM_QuadraticLaunchpad_Exposed());
        VM_QuadraticLaunchpad_Exposed newLaunchpad =
            VM_QuadraticLaunchpad_Exposed(Clones.clone(impl));

        _setUpOrchestrator(newLaunchpad);

        VM_IQuadraticVirtualSupplyRedemption.BondingCurveProperties memory
            bondingCurveProperties =
            VM_IQuadraticVirtualSupplyRedemption.BondingCurveProperties({
                    formula: address(quadraticFormula),
                    initialIssuanceSupply: INITIAL_ISSUANCE_SUPPLY,
                    initialCollateralSupply: INITIAL_COLLATERAL_SUPPLY,
                    reserveRatioForBuying: RESERVE_RATIO_BUYING,
                    reserveRatioForSelling: RESERVE_RATIO_SELLING,
                    buyFee: BUY_FEE,
                    sellFee: SELL_FEE,
                    buyIsOpen: BUY_IS_OPEN,
                    sellIsOpen: SELL_IS_OPEN
                });

        bytes memory configData = abi.encode(
            address(issuanceToken),
            address(_token),
            feeVault,
            THRESHOLD,
            uint(type(uint128).max) + 1, // Too large
            VAULT_ALLOCATION_BPS,
            bondingCurveProperties,
            vault
        );

        vm.expectRevert(
            VM_IQuadraticLaunchpad.FM_BC_Bancor_Launchpad__InvalidMaxIssuanceSupply
                .selector
        );
        newLaunchpad.init(_orchestrator, _METADATA, configData);
    }

    function testInit_RevertsIfFeeVaultZeroAddress() public {
        address impl = address(new VM_QuadraticLaunchpad_Exposed());
        VM_QuadraticLaunchpad_Exposed newLaunchpad =
            VM_QuadraticLaunchpad_Exposed(Clones.clone(impl));

        _setUpOrchestrator(newLaunchpad);

        VM_IQuadraticVirtualSupplyRedemption.BondingCurveProperties memory
            bondingCurveProperties =
            VM_IQuadraticVirtualSupplyRedemption.BondingCurveProperties({
                    formula: address(quadraticFormula),
                    initialIssuanceSupply: INITIAL_ISSUANCE_SUPPLY,
                    initialCollateralSupply: INITIAL_COLLATERAL_SUPPLY,
                    reserveRatioForBuying: RESERVE_RATIO_BUYING,
                    reserveRatioForSelling: RESERVE_RATIO_SELLING,
                    buyFee: BUY_FEE,
                    sellFee: SELL_FEE,
                    buyIsOpen: BUY_IS_OPEN,
                    sellIsOpen: SELL_IS_OPEN
                });

        bytes memory configData = abi.encode(
            address(issuanceToken),
            address(_token),
            address(0), // Zero fee vault
            THRESHOLD,
            MAX_SUPPLY,
            VAULT_ALLOCATION_BPS,
            bondingCurveProperties,
            vault
        );

        vm.expectRevert(
            VM_IQuadraticLaunchpad.FM_BC_Bancor_Launchpad__InvalidFeeVault
            .selector
        );
        newLaunchpad.init(_orchestrator, _METADATA, configData);
    }

    function testInit_AllowsVaultAsZeroAddress() public {
        address impl = address(new VM_QuadraticLaunchpad_Exposed());
        VM_QuadraticLaunchpad_Exposed newLaunchpad =
            VM_QuadraticLaunchpad_Exposed(Clones.clone(impl));

        _setUpOrchestrator(newLaunchpad);

        VM_IQuadraticVirtualSupplyRedemption.BondingCurveProperties memory
            bondingCurveProperties =
            VM_IQuadraticVirtualSupplyRedemption.BondingCurveProperties({
                    formula: address(quadraticFormula),
                    initialIssuanceSupply: INITIAL_ISSUANCE_SUPPLY,
                    initialCollateralSupply: INITIAL_COLLATERAL_SUPPLY,
                    reserveRatioForBuying: RESERVE_RATIO_BUYING,
                    reserveRatioForSelling: RESERVE_RATIO_SELLING,
                    buyFee: BUY_FEE,
                    sellFee: SELL_FEE,
                    buyIsOpen: BUY_IS_OPEN,
                    sellIsOpen: SELL_IS_OPEN
                });

        bytes memory configData = abi.encode(
            address(issuanceToken),
            address(_token),
            feeVault,
            THRESHOLD,
            MAX_SUPPLY,
            VAULT_ALLOCATION_BPS,
            bondingCurveProperties,
            address(0) // Zero vault (to be set later via dependencies)
        );

        // Should not revert
        newLaunchpad.init(_orchestrator, _METADATA, configData);
        assertEq(newLaunchpad.vault(), address(0));
    }

    function testInit_SetsCorrectInitialState() public view {
        assertEq(launchpadBondingCurve.threshold(), THRESHOLD);
        assertEq(launchpadBondingCurve.vault(), vault);
        assertEq(launchpadBondingCurve.feeVault(), feeVault);
        assertEq(address(launchpadBondingCurve.token()), address(_token));
        assertEq(
            launchpadBondingCurve.issuanceTokenAddress(), address(issuanceToken)
        );
    }

    // =========================================================================
    // BUYFOR() TESTS
    // =========================================================================

    /* BUYFOR() TESTS

    These tests verify the main purchase function and threshold triggering:

    ├── testBuyFor_RevertsIfVaultNotSet
    │   └── Cannot purchase if vault dependency not supplied
    │
    ├── testBuyFor_ExecutesSuccessfully
    │   └── Successful token purchase with valid parameters
    │
    ├── testBuyFor_TriggersThresholdWhenReached
    │   └── Reaching threshold triggers pool creation and closes buy/sell
    │
    ├── testBuyFor_LargeAmounts
    │   └── Handles large purchase amounts (100,000 tokens)
    │
    └── testBuyFor_MultipleBuyers
        └── Multiple independent buyers can purchase sequentially
    */

    function testBuyFor_RevertsIfVaultNotSet() public {
        // Deploy a new instance with vault set to zero
        address impl = address(new VM_QuadraticLaunchpad_Exposed());
        VM_QuadraticLaunchpad_Exposed newLaunchpad =
            VM_QuadraticLaunchpad_Exposed(Clones.clone(impl));

        _setUpOrchestrator(newLaunchpad);

        VM_IQuadraticVirtualSupplyRedemption.BondingCurveProperties memory
            bondingCurveProperties =
            VM_IQuadraticVirtualSupplyRedemption.BondingCurveProperties({
                    formula: address(quadraticFormula),
                    initialIssuanceSupply: INITIAL_ISSUANCE_SUPPLY,
                    initialCollateralSupply: INITIAL_COLLATERAL_SUPPLY,
                    reserveRatioForBuying: RESERVE_RATIO_BUYING,
                    reserveRatioForSelling: RESERVE_RATIO_SELLING,
                    buyFee: BUY_FEE,
                    sellFee: SELL_FEE,
                    buyIsOpen: BUY_IS_OPEN,
                    sellIsOpen: SELL_IS_OPEN
                });

        bytes memory configData = abi.encode(
            address(issuanceToken),
            address(_token),
            feeVault,
            THRESHOLD,
            MAX_SUPPLY,
            VAULT_ALLOCATION_BPS,
            bondingCurveProperties,
            address(0) // No vault
        );

        newLaunchpad.init(_orchestrator, _METADATA, configData);

        // Set issuance token minter
        issuanceToken.setMinter(address(newLaunchpad), true);

        // Supply dependencies - only poolCreator, vault should remain unset
        address[] memory dependencies = new address[](2);
        dependencies[0] = address(poolCreator);
        dependencies[1] = address(0); // Vault stays as zero
        newLaunchpad.supplyDependencies(dependencies);

        // Fund buyer
        uint depositAmount = 1000 * 1e18;
        _token.mint(buyer, depositAmount);
        vm.startPrank(buyer);
        _token.approve(address(newLaunchpad), depositAmount);
        uint minAmountOut = newLaunchpad.calculatePurchaseReturn(depositAmount);

        vm.expectRevert(
            VM_IQuadraticLaunchpad.FM_BC_Bancor_Launchpad__VaultNotSet.selector
        );
        newLaunchpad.buyFor(buyer, depositAmount, minAmountOut);
        vm.stopPrank();
    }

    function testBuyFor_ExecutesSuccessfully() public {
        uint depositAmount = 1000 * 1e18;
        _token.mint(buyer, depositAmount);

        vm.startPrank(buyer);
        _token.approve(address(launchpadBondingCurve), depositAmount);

        uint balanceBefore = issuanceToken.balanceOf(buyer);
        uint minAmountOut =
            launchpadBondingCurve.calculatePurchaseReturn(depositAmount);
        launchpadBondingCurve.buyFor(buyer, depositAmount, minAmountOut);
        uint balanceAfter = issuanceToken.balanceOf(buyer);

        assertTrue(balanceAfter > balanceBefore);
        vm.stopPrank();
    }

    function testBuyFor_TriggersThresholdWhenReached() public {
        uint depositAmount = THRESHOLD + 100 * 1e18;
        _token.mint(buyer, depositAmount);

        vm.startPrank(buyer);
        _token.approve(address(launchpadBondingCurve), depositAmount);

        uint minAmountOut =
            launchpadBondingCurve.calculatePurchaseReturn(depositAmount);
        launchpadBondingCurve.buyFor(buyer, depositAmount, minAmountOut);
        vm.stopPrank();

        // After threshold, buying should be closed
        assertFalse(launchpadBondingCurve.buyIsOpen());
        assertFalse(launchpadBondingCurve.sellIsOpen());
    }

    function testBuyFor_LargeAmounts() public {
        uint depositAmount = 100_000 * 1e18;
        _token.mint(buyer, depositAmount);

        vm.startPrank(buyer);
        _token.approve(address(launchpadBondingCurve), depositAmount);

        uint minAmountOut =
            launchpadBondingCurve.calculatePurchaseReturn(depositAmount);
        launchpadBondingCurve.buyFor(buyer, depositAmount, minAmountOut);
        assertTrue(issuanceToken.balanceOf(buyer) > 0);
        vm.stopPrank();
    }

    function testBuyFor_MultipleBuyers() public {
        address buyer2 = makeAddr("buyer2");
        uint depositAmount = 500 * 1e18;

        // Buyer 1
        _token.mint(buyer, depositAmount);
        vm.startPrank(buyer);
        _token.approve(address(launchpadBondingCurve), depositAmount);
        uint minAmountOut1 =
            launchpadBondingCurve.calculatePurchaseReturn(depositAmount);
        launchpadBondingCurve.buyFor(buyer, depositAmount, minAmountOut1);
        vm.stopPrank();

        // Buyer 2
        _token.mint(buyer2, depositAmount);
        vm.startPrank(buyer2);
        _token.approve(address(launchpadBondingCurve), depositAmount);
        uint minAmountOut2 =
            launchpadBondingCurve.calculatePurchaseReturn(depositAmount);
        launchpadBondingCurve.buyFor(buyer2, depositAmount, minAmountOut2);
        vm.stopPrank();

        assertTrue(issuanceToken.balanceOf(buyer) > 0);
        assertTrue(issuanceToken.balanceOf(buyer2) > 0);
    }

    // =========================================================================
    // VIEW FUNCTIONS TESTS
    // =========================================================================

    /* VIEW FUNCTIONS TESTS

    These tests verify all public view functions return correct values:

    ├── testToken_ReturnsCorrectAddress
    │   └── Returns the collateral token address
    │
    ├── testThreshold_ReturnsCorrectValue
    │   └── Returns the configured threshold value
    │
    ├── testVault_ReturnsCorrectAddress
    │   └── Returns the vault address
    │
    ├── testFeeVault_ReturnsCorrectAddress
    │   └── Returns the fee vault address
    │
    ├── testIssuanceTokenAddress_ReturnsCorrectAddress
    │   └── Returns the issuance token address
    │
    └── testThresholdProgress_ReturnsCurrentBalance
        └── Returns current contract collateral balance (progress toward threshold)
    */

    function testToken_ReturnsCorrectAddress() public view {
        assertEq(address(launchpadBondingCurve.token()), address(_token));
    }

    function testThreshold_ReturnsCorrectValue() public view {
        assertEq(launchpadBondingCurve.threshold(), THRESHOLD);
    }

    function testVault_ReturnsCorrectAddress() public view {
        assertEq(launchpadBondingCurve.vault(), vault);
    }

    function testFeeVault_ReturnsCorrectAddress() public view {
        assertEq(launchpadBondingCurve.feeVault(), feeVault);
    }

    function testIssuanceTokenAddress_ReturnsCorrectAddress() public view {
        assertEq(
            launchpadBondingCurve.issuanceTokenAddress(), address(issuanceToken)
        );
    }

    function testThresholdProgress_ReturnsCurrentBalance() public {
        assertEq(launchpadBondingCurve.thresholdProgress(), 0);

        uint depositAmount = 1000 * 1e18;
        _token.mint(buyer, depositAmount);

        vm.startPrank(buyer);
        _token.approve(address(launchpadBondingCurve), depositAmount);
        uint minAmountOut =
            launchpadBondingCurve.calculatePurchaseReturn(depositAmount);
        launchpadBondingCurve.buyFor(buyer, depositAmount, minAmountOut);
        vm.stopPrank();

        // Should be greater than 0 after deposit (accounting for fees)
        assertTrue(launchpadBondingCurve.thresholdProgress() > 0);
    }

    // =========================================================================
    // SQRT PRICE CALCULATION TESTS
    // =========================================================================

    /* SQRT PRICE CALCULATION TESTS

    These tests verify the Uniswap V3 price calculation logic for pool initialization:

    ├── testCalculateSqrtPriceX96_ZeroPrice_Reverts
    │   └── Reverts with InvalidPrice when price is zero
    │
    ├── testCalculateSqrtPriceX96_ValidPrice
    │   └── Returns valid sqrtPriceX96 for standard price (1e18)
    │
    ├── testCalculateSqrtPriceX96_OnePrice
    │   └── Returns exactly Q96 when price is 1 (sqrt(1) * 2^96 = 2^96)
    │
    ├── testCalculateSqrtPriceX96_VerySmallPrice
    │   └── Handles very small prices (100) correctly
    │
    ├── testCalculateSqrtPriceX96_VeryLargePrice
    │   └── Handles very large prices (1e30) correctly
    │
    ├── testCalculateSqrtPriceX96_PriceTooLarge_Reverts
    │   └── Reverts with PriceTooLarge when price * Q96 would overflow
    │
    ├── testCalculateSqrtPriceX96_SqrtPriceX96Overflow_Reverts
    │   └── Reverts with SqrtPriceX96Overflow when result > uint160.max
    │
    └── testCalculateSqrtPriceX96Fuzz
        └── Fuzz test across all valid price ranges (257 runs)
    */

    function testCalculateSqrtPriceX96_ZeroPrice_Reverts() public {
        vm.expectRevert(
            VM_IQuadraticLaunchpad.FM_BC_Bancor_Launchpad__InvalidPrice.selector
        );
        launchpadBondingCurve.exposed_calculateSqrtPriceX96(0);
    }

    function testCalculateSqrtPriceX96_ValidPrice() public view {
        uint price = 1e18;
        uint160 sqrtPriceX96 =
            launchpadBondingCurve.exposed_calculateSqrtPriceX96(price);
        assertTrue(sqrtPriceX96 > 0);
    }

    function testCalculateSqrtPriceX96_OnePrice() public view {
        uint price = 1;
        uint160 sqrtPriceX96 =
            launchpadBondingCurve.exposed_calculateSqrtPriceX96(price);
        // sqrt(1) * 2^96 = 2^96
        assertEq(sqrtPriceX96, launchpadBondingCurve.getQ96());
    }

    function testCalculateSqrtPriceX96_VerySmallPrice() public view {
        uint price = 100;
        uint160 sqrtPriceX96 =
            launchpadBondingCurve.exposed_calculateSqrtPriceX96(price);
        assertTrue(sqrtPriceX96 > 0);
    }

    function testCalculateSqrtPriceX96_VeryLargePrice() public view {
        uint price = 1e30;
        uint160 sqrtPriceX96 =
            launchpadBondingCurve.exposed_calculateSqrtPriceX96(price);
        assertTrue(sqrtPriceX96 > 0);
    }

    function testCalculateSqrtPriceX96_PriceTooLarge_Reverts() public {
        // Price that would overflow when multiplied by Q96
        uint price = type(uint).max / launchpadBondingCurve.getQ96() + 1;
        vm.expectRevert(
            VM_IQuadraticLaunchpad.FM_BC_Bancor_Launchpad__PriceTooLarge
            .selector
        );
        launchpadBondingCurve.exposed_calculateSqrtPriceX96(price);
    }

    function testCalculateSqrtPriceX96_SqrtPriceX96Overflow_Reverts() public {
        // Price that would cause sqrtPriceX96 to overflow uint160
        // We need sqrt(price) * Q96 > type(uint160).max
        // sqrt(price) > type(uint160).max / Q96
        uint maxSqrtPrice = type(uint160).max / launchpadBondingCurve.getQ96();
        uint price = (maxSqrtPrice + 1) * (maxSqrtPrice + 1);

        vm.expectRevert(
            VM_IQuadraticLaunchpad.FM_BC_Bancor_Launchpad__SqrtPriceX96Overflow
                .selector
        );
        launchpadBondingCurve.exposed_calculateSqrtPriceX96(price);
    }

    function testCalculateSqrtPriceX96Fuzz(uint price) public view {
        // Bound price to valid range that won't cause overflow
        // Maximum safe price: (type(uint160).max / Q96)^2
        uint maxSqrtPrice = type(uint160).max / launchpadBondingCurve.getQ96();
        uint maxSafePrice = maxSqrtPrice * maxSqrtPrice;

        price = bound(price, 1, maxSafePrice);

        uint160 sqrtPriceX96 =
            launchpadBondingCurve.exposed_calculateSqrtPriceX96(price);
        assertTrue(sqrtPriceX96 > 0);
    }

    // =========================================================================
    // DEPENDENCY MANAGEMENT TESTS
    // =========================================================================

    /* DEPENDENCY MANAGEMENT TESTS

    These tests verify interface support (ERC165) and dependency injection:

    ├── testSupportsInterface_LaunchpadInterface
    │   └── Supports VM_IQuadraticLaunchpad interface
    │
    ├── testSupportsInterface_FundingManagerInterface
    │   └── Supports VM_IVaultManager interface
    │
    ├── testSupportsInterface_InvalidInterfaces
    │   └── Returns false for invalid interface IDs
    │
    ├── testSupplyDependencies_SetsPoolCreator
    │   └── Correctly sets poolCreator and vault via dependency injection
    │
    └── testSupplyDependencies_VaultAlreadySet_SkipsVaultDependency
        └── Skips vault dependency when already set during initialization
    */

    function testSupportsInterface_LaunchpadInterface() public view {
        assertTrue(
            launchpadBondingCurve.supportsInterface(
                type(VM_IQuadraticLaunchpad).interfaceId
            )
        );
    }

    function testSupportsInterface_FundingManagerInterface() public view {
        assertTrue(
            launchpadBondingCurve.supportsInterface(
                type(VM_IVaultManager).interfaceId
            )
        );
    }

    function testSupportsInterface_InvalidInterfaces() public view {
        assertFalse(launchpadBondingCurve.supportsInterface(0xffffffff));
        assertFalse(launchpadBondingCurve.supportsInterface(0x00000000));
    }

    function testSupplyDependencies_SetsPoolCreator() public {
        // Deploy a new instance
        address impl = address(new VM_QuadraticLaunchpad_Exposed());
        VM_QuadraticLaunchpad_Exposed newLaunchpad =
            VM_QuadraticLaunchpad_Exposed(Clones.clone(impl));

        _setUpOrchestrator(newLaunchpad);

        VM_IQuadraticVirtualSupplyRedemption.BondingCurveProperties memory
            bondingCurveProperties =
            VM_IQuadraticVirtualSupplyRedemption.BondingCurveProperties({
                    formula: address(quadraticFormula),
                    initialIssuanceSupply: INITIAL_ISSUANCE_SUPPLY,
                    initialCollateralSupply: INITIAL_COLLATERAL_SUPPLY,
                    reserveRatioForBuying: RESERVE_RATIO_BUYING,
                    reserveRatioForSelling: RESERVE_RATIO_SELLING,
                    buyFee: BUY_FEE,
                    sellFee: SELL_FEE,
                    buyIsOpen: BUY_IS_OPEN,
                    sellIsOpen: SELL_IS_OPEN
                });

        bytes memory configData = abi.encode(
            address(issuanceToken),
            address(_token),
            feeVault,
            THRESHOLD,
            MAX_SUPPLY,
            VAULT_ALLOCATION_BPS,
            bondingCurveProperties,
            vault
        );

        newLaunchpad.init(_orchestrator, _METADATA, configData);

        // Supply dependencies
        address[] memory dependencies = new address[](2);
        dependencies[0] = address(poolCreator);
        dependencies[1] = vault;
        newLaunchpad.supplyDependencies(dependencies);

        assertEq(address(newLaunchpad.poolCreator()), address(poolCreator));
        assertEq(newLaunchpad.vault(), vault);
    }

    function testSupplyDependencies_VaultAlreadySet_SkipsVaultDependency()
        public
    {
        // Deploy a new instance with vault already set
        address impl = address(new VM_QuadraticLaunchpad_Exposed());
        VM_QuadraticLaunchpad_Exposed newLaunchpad =
            VM_QuadraticLaunchpad_Exposed(Clones.clone(impl));

        _setUpOrchestrator(newLaunchpad);

        VM_IQuadraticVirtualSupplyRedemption.BondingCurveProperties memory
            bondingCurveProperties =
            VM_IQuadraticVirtualSupplyRedemption.BondingCurveProperties({
                    formula: address(quadraticFormula),
                    initialIssuanceSupply: INITIAL_ISSUANCE_SUPPLY,
                    initialCollateralSupply: INITIAL_COLLATERAL_SUPPLY,
                    reserveRatioForBuying: RESERVE_RATIO_BUYING,
                    reserveRatioForSelling: RESERVE_RATIO_SELLING,
                    buyFee: BUY_FEE,
                    sellFee: SELL_FEE,
                    buyIsOpen: BUY_IS_OPEN,
                    sellIsOpen: SELL_IS_OPEN
                });

        bytes memory configData = abi.encode(
            address(issuanceToken),
            address(_token),
            feeVault,
            THRESHOLD,
            MAX_SUPPLY,
            VAULT_ALLOCATION_BPS,
            bondingCurveProperties,
            vault // Vault already set
        );

        newLaunchpad.init(_orchestrator, _METADATA, configData);

        // Supply dependencies - vault should be skipped
        address[] memory dependencies = new address[](1);
        dependencies[0] = address(poolCreator);
        newLaunchpad.supplyDependencies(dependencies);

        assertEq(address(newLaunchpad.poolCreator()), address(poolCreator));
        assertEq(newLaunchpad.vault(), vault); // Still the original vault
    }

    // =========================================================================
    // THRESHOLD REACHED TESTS
    // =========================================================================

    /* THRESHOLD REACHED TESTS

    These tests verify the internal thresholdReached() logic and post-threshold behavior:

    ├── testThresholdReached_ClosesAllFunctionalities
    │   └── Closes both buy and sell functionalities after pool creation
    │
    ├── testThresholdReached_TransfersProjectFeesToFeeVault
    │   └── Transfers collected project fees to fee vault and emits event
    │
    ├── testThresholdReached_TransfersRemainingBalanceToVault
    │   └── Transfers remaining collateral balance to vault after fees
    │
    └── testThresholdReached_SkipsPoolCreationIfInsufficientTokens
        └── Skips pool creation if token amounts < 1000 (minimum required)
    */

    function testThresholdReached_ClosesAllFunctionalities() public {
        // Setup: ensure vault and poolCreator are set
        launchpadBondingCurve.setPoolCreator(address(poolCreator));

        // Fund the contract to pass threshold
        _token.mint(address(launchpadBondingCurve), THRESHOLD);

        // Set initial buy/sell state
        launchpadBondingCurve.setBuyIsOpen(true);
        launchpadBondingCurve.setSellIsOpen(true);

        // Mint issuance tokens to the contract for pool creation
        issuanceToken.mint(address(launchpadBondingCurve), 10_000 * 1e18);

        // Call threshold reached
        launchpadBondingCurve.exposed_thresholdReached();

        // Verify buy and sell are closed
        assertFalse(launchpadBondingCurve.buyIsOpen());
        assertFalse(launchpadBondingCurve.sellIsOpen());
    }

    function testThresholdReached_TransfersProjectFeesToFeeVault() public {
        // Setup
        launchpadBondingCurve.setPoolCreator(address(poolCreator));

        uint projectFees = 100 * 1e18;
        launchpadBondingCurve.setProjectCollateralFeeCollected(projectFees);

        // Fund the contract
        _token.mint(address(launchpadBondingCurve), THRESHOLD + projectFees);

        // Mint issuance tokens
        issuanceToken.mint(address(launchpadBondingCurve), 10_000 * 1e18);

        uint feeVaultBalanceBefore = _token.balanceOf(feeVault);

        // Expect event
        vm.expectEmit(true, true, false, true);
        emit VM_IQuadraticLaunchpad.ProjectFeesTransferredToFeeVault(
            feeVault, projectFees
        );

        launchpadBondingCurve.exposed_thresholdReached();

        uint feeVaultBalanceAfter = _token.balanceOf(feeVault);
        assertEq(feeVaultBalanceAfter - feeVaultBalanceBefore, projectFees);
    }

    function testThresholdReached_TransfersRemainingBalanceToVault() public {
        // Setup
        launchpadBondingCurve.setPoolCreator(address(poolCreator));

        // Fund the contract
        _token.mint(address(launchpadBondingCurve), THRESHOLD);

        // Mint issuance tokens
        issuanceToken.mint(address(launchpadBondingCurve), 10_000 * 1e18);

        uint vaultBalanceBefore = _token.balanceOf(vault);

        launchpadBondingCurve.exposed_thresholdReached();

        uint vaultBalanceAfter = _token.balanceOf(vault);
        assertTrue(vaultBalanceAfter > vaultBalanceBefore);
    }

    function testThresholdReached_SkipsPoolCreationIfInsufficientTokens()
        public
    {
        // Setup
        launchpadBondingCurve.setPoolCreator(address(poolCreator));

        // Fund with very small amount (below 1000 tokens minimum)
        _token.mint(address(launchpadBondingCurve), 100);

        // Expect skip event
        vm.expectEmit(false, false, false, false);
        emit VM_IQuadraticLaunchpad.SkippingPoolCreationDueToNotEnoughTokens(
            0, 0
        );

        launchpadBondingCurve.exposed_thresholdReached();
    }

    // =========================================================================
    // POOL CREATION TESTS
    // =========================================================================

    /* POOL CREATION TESTS

    These tests verify the Uniswap V3 pool creation logic:

    ├── testCreatePool_RevertsIfPoolCreatorNotSet
    │   └── Reverts with LM_PoolCreatorNotSet when poolCreator is zero address
    │
    └── testCreatePool_EmitsPoolCreatedEvent
        └── Emits PoolCreated event with pool address and token amounts
    */

    function testCreatePool_RevertsIfPoolCreatorNotSet() public {
        // Setup without pool creator
        launchpadBondingCurve.setPoolCreator(address(0));

        vm.expectRevert(
            VM_IQuadraticLaunchpad.FM_BC_Bancor_Launchpad__LM_PoolCreatorNotSet
                .selector
        );
        launchpadBondingCurve.exposed_createPool(1000 * 1e18, 1000 * 1e18, 1);
    }

    function testCreatePool_EmitsPoolCreatedEvent() public {
        // Setup
        launchpadBondingCurve.setPoolCreator(address(poolCreator));

        uint collateralAmount = 5000 * 1e18;
        uint issuanceAmount = 5000 * 1e18;

        // Mint tokens to contract
        _token.mint(address(launchpadBondingCurve), collateralAmount);
        issuanceToken.mint(address(launchpadBondingCurve), issuanceAmount);

        uint160 sqrtPriceX96 = uint160(launchpadBondingCurve.getQ96());

        // Expect pool created event
        vm.expectEmit(false, false, false, false);
        emit VM_IQuadraticLaunchpad.PoolCreated(address(0), 0, 0, 0);

        launchpadBondingCurve.exposed_createPool(
            collateralAmount, issuanceAmount, sqrtPriceX96
        );
    }

    // =========================================================================
    // EDGE CASES
    // =========================================================================

    /* EDGE CASES

    These tests verify edge cases and boundary conditions:

    ├── testEdgeCase_BuyForDifferentReceiver
    │   └── Tokens can be purchased for a different receiver address
    │
    ├── testEdgeCase_MinimumBuyAmount
    │   └── Handles minimum purchase amount (1 token) correctly
    │
    └── testEdgeCase_MultiplePurchasesSameBuyer
        └── Same buyer can make multiple sequential purchases
    */

    function testEdgeCase_BuyForDifferentReceiver() public {
        address receiver = makeAddr("receiver");
        uint depositAmount = 1000 * 1e18;
        _token.mint(buyer, depositAmount);

        vm.startPrank(buyer);
        _token.approve(address(launchpadBondingCurve), depositAmount);
        uint minAmountOut =
            launchpadBondingCurve.calculatePurchaseReturn(depositAmount);
        launchpadBondingCurve.buyFor(receiver, depositAmount, minAmountOut);
        vm.stopPrank();

        assertTrue(issuanceToken.balanceOf(receiver) > 0);
        assertEq(issuanceToken.balanceOf(buyer), 0);
    }

    function testEdgeCase_MinimumBuyAmount() public {
        uint depositAmount = 1e18; // Reasonable minimum amount (1 token)
        _token.mint(buyer, depositAmount);

        vm.startPrank(buyer);
        _token.approve(address(launchpadBondingCurve), depositAmount);
        uint minAmountOut =
            launchpadBondingCurve.calculatePurchaseReturn(depositAmount);
        launchpadBondingCurve.buyFor(buyer, depositAmount, minAmountOut);
        vm.stopPrank();

        // Should execute without reverting
        assertTrue(issuanceToken.balanceOf(buyer) > 0);
    }

    function testEdgeCase_MultiplePurchasesSameBuyer() public {
        uint depositAmount = 500 * 1e18;

        // First purchase
        _token.mint(buyer, depositAmount);
        vm.startPrank(buyer);
        _token.approve(address(launchpadBondingCurve), depositAmount);
        uint minAmountOut1 =
            launchpadBondingCurve.calculatePurchaseReturn(depositAmount);
        launchpadBondingCurve.buyFor(buyer, depositAmount, minAmountOut1);
        vm.stopPrank();

        uint balanceAfterFirst = issuanceToken.balanceOf(buyer);

        // Second purchase
        _token.mint(buyer, depositAmount);
        vm.startPrank(buyer);
        _token.approve(address(launchpadBondingCurve), depositAmount);
        uint minAmountOut2 =
            launchpadBondingCurve.calculatePurchaseReturn(depositAmount);
        launchpadBondingCurve.buyFor(buyer, depositAmount, minAmountOut2);
        vm.stopPrank();

        uint balanceAfterSecond = issuanceToken.balanceOf(buyer);
        assertTrue(balanceAfterSecond > balanceAfterFirst);
    }

    // =========================================================================
    // INTEGRATION TESTS
    // =========================================================================

    /* INTEGRATION TESTS

    These tests verify end-to-end integration scenarios and state transitions:

    ├── testIntegration_FullWorkflow
    │   └── Complete lifecycle: init → purchases → threshold → pool creation
    │
    └── testIntegration_StateTransitions
        └── State transitions from open (buy/sell) to closed after threshold
    */

    function testIntegration_FullWorkflow() public {
        // 1. Initial state check
        assertEq(launchpadBondingCurve.thresholdProgress(), 0);
        assertTrue(launchpadBondingCurve.buyIsOpen());

        // 2. Buy tokens
        uint depositAmount = 5000 * 1e18;
        _token.mint(buyer, depositAmount);
        vm.startPrank(buyer);
        _token.approve(address(launchpadBondingCurve), depositAmount);
        uint minAmountOut1 =
            launchpadBondingCurve.calculatePurchaseReturn(depositAmount);
        launchpadBondingCurve.buyFor(buyer, depositAmount, minAmountOut1);
        vm.stopPrank();

        // 3. Verify buyer received tokens
        assertTrue(issuanceToken.balanceOf(buyer) > 0);

        // 4. Reach threshold
        uint remainingAmount = THRESHOLD + 1000 * 1e18;
        _token.mint(buyer, remainingAmount);
        vm.startPrank(buyer);
        _token.approve(address(launchpadBondingCurve), remainingAmount);
        uint minAmountOut2 =
            launchpadBondingCurve.calculatePurchaseReturn(remainingAmount);
        launchpadBondingCurve.buyFor(buyer, remainingAmount, minAmountOut2);
        vm.stopPrank();

        // 5. Verify pool creation and closure
        assertFalse(launchpadBondingCurve.buyIsOpen());
        assertFalse(launchpadBondingCurve.sellIsOpen());
    }

    function testIntegration_StateTransitions() public {
        // Initial: buying open, selling open
        assertTrue(launchpadBondingCurve.buyIsOpen());
        assertTrue(launchpadBondingCurve.sellIsOpen());

        // Reach threshold
        uint depositAmount = THRESHOLD + 100 * 1e18;
        _token.mint(buyer, depositAmount);
        vm.startPrank(buyer);
        _token.approve(address(launchpadBondingCurve), depositAmount);
        uint minAmountOut =
            launchpadBondingCurve.calculatePurchaseReturn(depositAmount);
        launchpadBondingCurve.buyFor(buyer, depositAmount, minAmountOut);
        vm.stopPrank();

        // Final: both closed
        assertFalse(launchpadBondingCurve.buyIsOpen());
        assertFalse(launchpadBondingCurve.sellIsOpen());
    }
}

