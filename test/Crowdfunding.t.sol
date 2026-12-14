// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console} from "forge-std/Test.sol";
import {Crowdfunding} from "../src/Crowdfunding.sol";

contract CrowdfundingRefundGasTest is Test {
    Crowdfunding internal crowdfunding;
    address internal creator = makeAddr("creator");
    uint256 internal campaignId;

    function setUp() public {
        crowdfunding = new Crowdfunding();

        vm.prank(creator);
        campaignId = crowdfunding.createCampaign(100 ether, 3 days);

        // Create 20 contributors so we can compare two slices of 10
        for (uint256 i = 0; i < 20; i++) {
            address contributor = address(uint160(0x1000 + i));
            vm.deal(contributor, 1 ether);
            vm.prank(contributor);
            crowdfunding.contribute{value: 1 ether}(campaignId);
        }

        // Move past deadline with goal unmet (20 ETH raised < 100 ETH goal)
        vm.warp(block.timestamp + 3 days + 1);
    }

    function test_refundSlice() public {
        crowdfunding.refundSlice(campaignId, 0,10);
    }
    function test_refundClaim() public {
        for(uint256 i = 10 ; i < 20; i++){
            address contributor = address(uint160(0x1000 + i));
            vm.prank(contributor);
            crowdfunding.claimRefund(campaignId);
        }
    }
}