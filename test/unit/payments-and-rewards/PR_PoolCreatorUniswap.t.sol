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
import {PR_PoolCreatorUniswap} from "@pr/PR_PoolCreatorUniswap.sol";
import {PR_IPoolCreator} from "@pr/interfaces/PR_IPoolCreator.sol";

// Mocks
import {ERC20Mock} from "@mocks/token/ERC20Mock.sol";
import {
    PR_PositionManagerUniswapMock
} from "@mocks/payments-and-rewards/PR_PositionManagerUniswapMock.sol";
import {
    PR_PoolFactoryMock
} from "@mocks/payments-and-rewards/PR_PoolFactoryMock.sol";

// Errors
import {OZErrors} from "@testUtilities/OZErrors.sol";

contract PR_PoolCreatorUniswapTest is ModuleTest {
    // SuT
    PR_PoolCreatorUniswap poolCreator;

    // Mocks
    ERC20Mock collateralToken;
    ERC20Mock issuanceToken;
    PR_PositionManagerUniswapMock positionManager;
    PR_PoolFactoryMock poolFactory;

    // Test parameters
    uint constant COLLATERAL_AMOUNT = 1000e18;
    uint constant ISSUANCE_AMOUNT = 2000e18;
    uint160 constant SQRT_PRICE_X96 = 79_228_162_514_264_337_593_543_950_336; // 1:1 price

    // Events
    event PoolCreated(
        address indexed poolAddress,
        uint amount0,
        uint amount1,
        uint128 liquidity
    );

    function setUp() public {
        // Deploy mocks
        poolFactory = new PR_PoolFactoryMock();
        positionManager =
            new PR_PositionManagerUniswapMock(address(poolFactory));
        collateralToken = new ERC20Mock("Collateral", "COL", 18);
        issuanceToken = new ERC20Mock("Issuance", "ISS", 18);

        // Deploy pool creator
        address impl = address(new PR_PoolCreatorUniswap());
        poolCreator = PR_PoolCreatorUniswap(Clones.clone(impl));

        _setUpOrchestrator(poolCreator);

        // Initialize with position manager
        poolCreator.init(
            _orchestrator, _METADATA, abi.encode(address(positionManager))
        );
    }

    function testSupportsInterface() public view {
        assertTrue(
            poolCreator.supportsInterface(type(PR_IPoolCreator).interfaceId)
        );
    }

    function testInit() public view override(ModuleTest) {
        // Verify orchestrator linkage
        assertEq(
            address(poolCreator.orchestrator()),
            address(_orchestrator),
            "Orchestrator should be set correctly"
        );

        assertTrue(
            address(poolCreator) != address(0),
            "Pool creator should be initialized"
        );
    }

    function testReinitFails() public override(ModuleTest) {
        vm.expectRevert(OZErrors.Initializable__InvalidInitialization);
        poolCreator.init(
            _orchestrator, _METADATA, abi.encode(address(positionManager))
        );
    }

    function testInit_RevertsOnZeroAddress() public {
        address impl = address(new PR_PoolCreatorUniswap());
        PR_PoolCreatorUniswap newPoolCreator =
            PR_PoolCreatorUniswap(Clones.clone(impl));

        _setUpOrchestrator(newPoolCreator);

        vm.expectRevert();
        newPoolCreator.init(_orchestrator, _METADATA, abi.encode(address(0)));
    }

    //--------------------------------------------------------------------------
    // Tests: Create Pool Functionality with Uniswap V3

    /* Test createPool() with Uniswap V3

    ├── Given valid tokens, amounts, and price
    │   └── When pool creator creates pool
    │       └── Then pool should be created via Uniswap V3
    │           └── And liquidity should be added
    │           └── And tokens should be transferred
    │           └── And event should be emitted
    │
    ├── Given insufficient collateral balance
    │   └── When pool creator attempts to create pool
    │       └── Then it should revert with InsufficientCollateralBalance
    │
    ├── Given insufficient issuance balance
    │   └── When pool creator attempts to create pool
    │       └── Then it should revert with InsufficientIssuanceBalance
    │
    └── Given tokens need ordering
        └── When pool creator creates pool
            └── Then tokens should be ordered correctly (token0 < token1)
                └── And amounts should match ordered tokens
    */

    function testCreatePool_Success() public {
        // Setup: Give pool creator sufficient balance
        collateralToken.mint(address(poolCreator), COLLATERAL_AMOUNT);
        issuanceToken.mint(address(poolCreator), ISSUANCE_AMOUNT);

        // Execute
        (address poolAddress, uint128 liquidity, uint amount0, uint amount1) = poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            COLLATERAL_AMOUNT,
            ISSUANCE_AMOUNT,
            SQRT_PRICE_X96
        );

        // Verify pool was created
        assertNotEq(poolAddress, address(0), "Pool address should not be zero");
        assertTrue(liquidity > 0, "Liquidity should be greater than zero");
        assertTrue(amount0 > 0, "Amount0 should be greater than zero");
        assertTrue(amount1 > 0, "Amount1 should be greater than zero");
    }

    function testCreatePool_SuccessFuzz(
        uint collateralAmount,
        uint issuanceAmount
    ) public {
        // Bound amounts to reasonable ranges that produce non-zero liquidity
        collateralAmount = bound(collateralAmount, 1e18, type(uint96).max);
        issuanceAmount = bound(issuanceAmount, 1e18, type(uint96).max);

        // Setup: Give pool creator sufficient balance
        collateralToken.mint(address(poolCreator), collateralAmount);
        issuanceToken.mint(address(poolCreator), issuanceAmount);

        // Execute
        (address poolAddress, uint128 liquidity, uint amount0, uint amount1) = poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            collateralAmount,
            issuanceAmount,
            SQRT_PRICE_X96
        );

        // Verify
        assertNotEq(poolAddress, address(0));
        assertTrue(liquidity > 0);
        assertTrue(amount0 > 0);
        assertTrue(amount1 > 0);
    }

    function testCreatePool_RevertsOnInsufficientCollateralBalance() public {
        // Setup: Give pool creator insufficient collateral
        collateralToken.mint(address(poolCreator), COLLATERAL_AMOUNT - 1);
        issuanceToken.mint(address(poolCreator), ISSUANCE_AMOUNT);

        // Execute & Verify
        vm.expectRevert(
            PR_IPoolCreator.LM_PoolCreator__InsufficientCollateralBalance
            .selector
        );
        poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            COLLATERAL_AMOUNT,
            ISSUANCE_AMOUNT,
            SQRT_PRICE_X96
        );
    }

    function testCreatePool_RevertsOnInsufficientIssuanceBalance() public {
        // Setup: Give pool creator insufficient issuance tokens
        collateralToken.mint(address(poolCreator), COLLATERAL_AMOUNT);
        issuanceToken.mint(address(poolCreator), ISSUANCE_AMOUNT - 1);

        // Execute & Verify
        vm.expectRevert(
            PR_IPoolCreator.LM_PoolCreator__InsufficientIssuanceBalance.selector
        );
        poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            COLLATERAL_AMOUNT,
            ISSUANCE_AMOUNT,
            SQRT_PRICE_X96
        );
    }

    function testCreatePool_TokenOrderingCorrect() public {
        // Setup balances
        collateralToken.mint(address(poolCreator), COLLATERAL_AMOUNT);
        issuanceToken.mint(address(poolCreator), ISSUANCE_AMOUNT);

        // Execute
        (address poolAddress,, uint amount0, uint amount1) = poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            COLLATERAL_AMOUNT,
            ISSUANCE_AMOUNT,
            SQRT_PRICE_X96
        );

        // Verify pool was created and amounts are set
        assertNotEq(poolAddress, address(0));
        assertTrue(amount0 > 0);
        assertTrue(amount1 > 0);

        // Verify token ordering
        bool collateralIsToken0 =
            address(collateralToken) < address(issuanceToken);
        if (collateralIsToken0) {
            assertEq(amount0, COLLATERAL_AMOUNT, "amount0 should be collateral");
            assertEq(amount1, ISSUANCE_AMOUNT, "amount1 should be issuance");
        } else {
            assertEq(amount0, ISSUANCE_AMOUNT, "amount0 should be issuance");
            assertEq(amount1, COLLATERAL_AMOUNT, "amount1 should be collateral");
        }
    }

    function testCreatePool_EmitsEvent() public {
        // Setup
        collateralToken.mint(address(poolCreator), COLLATERAL_AMOUNT);
        issuanceToken.mint(address(poolCreator), ISSUANCE_AMOUNT);

        // Record logs
        vm.recordLogs();
        poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            COLLATERAL_AMOUNT,
            ISSUANCE_AMOUNT,
            SQRT_PRICE_X96
        );

        // Verify events were emitted
        Vm.Log[] memory entries = vm.getRecordedLogs();
        assertTrue(entries.length > 0, "No events emitted");
    }

    //--------------------------------------------------------------------------
    // Tests: Edge Cases

    function testCreatePool_MinimalAmounts() public {
        uint minAmount = 1e18; // Minimum amount that produces non-zero liquidity in mock

        // Setup
        collateralToken.mint(address(poolCreator), minAmount);
        issuanceToken.mint(address(poolCreator), minAmount);

        // Execute
        (address poolAddress, uint128 liquidity,,) = poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            minAmount,
            minAmount,
            SQRT_PRICE_X96
        );

        // Verify
        assertNotEq(poolAddress, address(0));
        assertTrue(liquidity > 0);
    }

    function testCreatePool_LargeAmounts() public {
        uint largeAmount = type(uint96).max;

        // Setup
        collateralToken.mint(address(poolCreator), largeAmount);
        issuanceToken.mint(address(poolCreator), largeAmount);

        // Execute
        (address poolAddress, uint128 liquidity,,) = poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            largeAmount,
            largeAmount,
            SQRT_PRICE_X96
        );

        // Verify
        assertNotEq(poolAddress, address(0));
        assertTrue(liquidity > 0);
    }

    function testCreatePool_DifferentPricesFuzz(uint160 sqrtPriceX96) public {
        // Bound to valid price range
        sqrtPriceX96 = uint160(bound(sqrtPriceX96, 1e10, type(uint160).max / 2));

        // Setup
        collateralToken.mint(address(poolCreator), COLLATERAL_AMOUNT);
        issuanceToken.mint(address(poolCreator), ISSUANCE_AMOUNT);

        // Execute with different prices
        (address poolAddress, uint128 liquidity,,) = poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            COLLATERAL_AMOUNT,
            ISSUANCE_AMOUNT,
            sqrtPriceX96
        );

        // Verify basic return values
        assertNotEq(poolAddress, address(0));
        assertTrue(liquidity > 0);
    }

    function testCreatePool_SamePoolTwice() public {
        // Setup
        collateralToken.mint(address(poolCreator), COLLATERAL_AMOUNT * 2);
        issuanceToken.mint(address(poolCreator), ISSUANCE_AMOUNT * 2);

        // First creation
        (address pool1,,,) = poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            COLLATERAL_AMOUNT,
            ISSUANCE_AMOUNT,
            SQRT_PRICE_X96
        );

        // Second creation with same tokens (should reuse pool)
        (address pool2,,,) = poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            COLLATERAL_AMOUNT,
            ISSUANCE_AMOUNT,
            SQRT_PRICE_X96
        );

        // Verify same pool address
        assertEq(pool1, pool2, "Should reuse existing pool");
    }

    //--------------------------------------------------------------------------
    // Integration Tests

    function testFullWorkflow_CreatePoolAndVerifyState() public {
        // Setup
        uint collateralAmount = 5000e18;
        uint issuanceAmount = 10_000e18;

        collateralToken.mint(address(poolCreator), collateralAmount);
        issuanceToken.mint(address(poolCreator), issuanceAmount);

        // Record initial balances
        uint initialCollateralBalance =
            collateralToken.balanceOf(address(poolCreator));
        uint initialIssuanceBalance =
            issuanceToken.balanceOf(address(poolCreator));

        // Execute
        (address poolAddress, uint128 liquidity, uint amount0, uint amount1) = poolCreator.createPool(
            address(collateralToken),
            address(issuanceToken),
            collateralAmount,
            issuanceAmount,
            SQRT_PRICE_X96
        );

        // Verify results
        assertNotEq(poolAddress, address(0), "Pool address should not be zero");
        assertTrue(liquidity > 0, "Liquidity should be greater than zero");
        assertTrue(amount0 > 0, "Amount0 should be greater than zero");
        assertTrue(amount1 > 0, "Amount1 should be greater than zero");

        // Verify total amounts used match initial amounts
        assertEq(
            amount0 + amount1,
            initialCollateralBalance + initialIssuanceBalance,
            "Total amounts should match"
        );
    }
}
