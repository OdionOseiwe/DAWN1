// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console} from "forge-std/Test.sol";
import {Crowdfunding} from "../src/Crowdfunding.sol";


/// A contributor contract that rejects any incoming ETH.
contract RejectingContributor {
    function contribute(Crowdfunding cf, uint256 campaignId) external payable {
        cf.contribute{value: msg.value}(campaignId);
    }

    function claimRefund(Crowdfunding cf, uint256 campaignId) external {
        cf.claimRefund(campaignId);
    }

    receive() external payable {
        revert("no ETH accepted");
    }
}

contract CrowdfundingReviewFixesTest is Test {
    Crowdfunding internal crowdfunding;
    RejectingContributor internal rejecter;
    address internal creator = makeAddr("creator");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");
    uint256 internal campaignId;

    // second campaign with many contributors, for batching/gas tests
    uint256 internal batchId;
    uint256 internal constant CONTRIBUTORS = 100;

    function setUp() public {
        crowdfunding = new Crowdfunding();
        rejecter = new RejectingContributor();

        vm.prank(creator);
        campaignId = crowdfunding.createCampaign(100 ether, 3 days);

        // alice, rejecter, bob each contribute 1 ETH (goal of 100 ETH is not met)
        vm.deal(alice, 1 ether);
        vm.prank(alice);
        crowdfunding.contribute{value: 1 ether}(campaignId);

        rejecter.contribute{value: 1 ether}(crowdfunding, campaignId);

        vm.deal(bob, 1 ether);
        vm.prank(bob);
        crowdfunding.contribute{value: 1 ether}(campaignId);

        vm.prank(creator);
        batchId = crowdfunding.createCampaign(200 ether, 3 days);
        for (uint256 i = 1; i <= CONTRIBUTORS; i++) {
            hoax(user(i), 1 ether);
            crowdfunding.contribute{value: 1 ether}(batchId);
        }

        vm.warp(block.timestamp + 3 days + 1);
    }

    function user(uint256 i) internal pure returns (address) {
        return address(uint160(i + 1000));
    }

    function test_withdraw_revertsWhenGoalUnmet() public {
        vm.prank(creator);
        vm.expectRevert(Crowdfunding.GoalNotMet.selector);
        crowdfunding.withdraw(campaignId);

        assertEq(address(crowdfunding).balance, 103 ether);
    }

    function test_refundSlice_isolatesFailedRefund() public {
        vm.expectEmit(true, true, false, true);
        emit Crowdfunding.RefundFailed(campaignId, address(rejecter), 1 ether);

        crowdfunding.refundSlice(campaignId, 0, 3); // does not revert

        assertEq(alice.balance, 1 ether);
        assertEq(bob.balance, 1 ether);
        assertEq(address(rejecter).balance, 0); // rejecter received nothing
        assertEq(crowdfunding.contributionOf(campaignId, address(rejecter)), 1 ether); // still owed
    }


    function test_claimRefund() public {
        vm.prank(alice);
        crowdfunding.claimRefund(campaignId);
        assertEq(alice.balance, 1 ether);
        assertEq(crowdfunding.contributionOf(campaignId, alice), 0);

    }

    function test_individualVsBatchedRefunds() public {
        uint256 gasStart = gasleft();
        for (uint256 i = 1; i <= 50; i++) {
            vm.prank(user(i));
            crowdfunding.claimRefund(batchId);
        }
        console.log("50 individual claims:", gasStart - gasleft());

        gasStart = gasleft();
        crowdfunding.refundSlice(batchId, 50, 100);
        console.log("50 batched refunds:", gasStart - gasleft());
        for (uint256 i = 1; i <= 100; i++) {
            assertEq(user(i).balance, 1 ether);
            assertEq(crowdfunding.contributionOf(batchId, user(i)), 0);
        }

        assertEq(address(crowdfunding).balance, 3 ether);
    }
}