import { expect } from 'chai';
import { ethers } from 'hardhat';
import { time } from '@nomicfoundation/hardhat-network-helpers';

describe('Marketplace', function () {
  async function deployFixture() {
    const [admin, backendSigner, seller, buyer, royaltyRecipient, feeRecipient] = await ethers.getSigners();
    const rewardNFT = await ethers.deployContract('RewardNFT', [
      admin.address,
      backendSigner.address,
      100,
      'ipfs://arenax-rewards/',
      royaltyRecipient.address,
      500,
    ]);
    const marketplace = await ethers.deployContract('Marketplace', [admin.address, feeRecipient.address, 250]);

    const requestId = ethers.id('marketplace-fixture-reward');
    const deadline = BigInt((await time.latest()) + 3_600);
    const network = await ethers.provider.getNetwork();
    const signature = await backendSigner.signTypedData(
      {
        name: 'ArenaX Reward',
        version: '1',
        chainId: network.chainId,
        verifyingContract: await rewardNFT.getAddress(),
      },
      {
        MintRequest: [
          { name: 'recipient', type: 'address' },
          { name: 'requestId', type: 'bytes32' },
          { name: 'deadline', type: 'uint256' },
        ],
      },
      { recipient: seller.address, requestId, deadline },
    );
    await rewardNFT.mintReward(seller.address, requestId, deadline, signature);

    return { marketplace, rewardNFT, admin, seller, buyer, royaltyRecipient, feeRecipient };
  }

  it('settles a listing, ERC-2981 royalty, and platform fee', async function () {
    const { marketplace, rewardNFT, seller, buyer, royaltyRecipient, feeRecipient } = await deployFixture();
    const price = ethers.parseEther('1');
    const expiry = BigInt((await time.latest()) + 86_400);
    const marketAddress = await marketplace.getAddress();

    await rewardNFT.connect(seller).approve(marketAddress, 1);
    await marketplace.connect(seller).list(await rewardNFT.getAddress(), 1, price, expiry);
    const listingId = await marketplace.listingIdFor(await rewardNFT.getAddress(), 1);

    await expect(marketplace.connect(buyer).buy(listingId, { value: price }))
      .to.changeEtherBalances(
        [seller, royaltyRecipient, feeRecipient],
        [ethers.parseEther('0.925'), ethers.parseEther('0.05'), ethers.parseEther('0.025')],
      )
      .and.to.emit(marketplace, 'Purchased')
      .withArgs(listingId, buyer.address, seller.address, price, ethers.parseEther('0.05'), ethers.parseEther('0.025'));

    expect(await rewardNFT.ownerOf(1)).to.equal(buyer.address);
    expect((await marketplace.getListing(listingId)).seller).to.equal(ethers.ZeroAddress);
  });

  it('rejects stale listings and allows the operator to pause settlement', async function () {
    const { marketplace, rewardNFT, admin, seller, buyer } = await deployFixture();
    const price = ethers.parseEther('0.1');
    const expiry = BigInt((await time.latest()) + 86_400);
    const marketAddress = await marketplace.getAddress();
    const listingId = await marketplace.listingIdFor(await rewardNFT.getAddress(), 1);

    await rewardNFT.connect(seller).approve(marketAddress, 1);
    await marketplace.connect(seller).list(await rewardNFT.getAddress(), 1, price, expiry);
    await rewardNFT.connect(seller).approve(ethers.ZeroAddress, 1);
    await expect(marketplace.connect(buyer).buy(listingId, { value: price })).to.be.revertedWithCustomError(
      marketplace,
      'MarketplaceNotApproved',
    );

    await marketplace.connect(admin).pause();
    await expect(marketplace.connect(seller).cancelListing(listingId)).to.not.be.reverted;
    await expect(marketplace.connect(seller).list(await rewardNFT.getAddress(), 1, price, expiry)).to.be.revertedWithCustomError(
      marketplace,
      'EnforcedPause',
    );
  });
});
