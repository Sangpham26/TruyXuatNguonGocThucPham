// scripts/deploy-and-test.js
import hre from "hardhat";
import { parseEther, formatEther } from "viem";

async function main() {
  // Hardhat v3: lấy viem từ network.connect()
  const { viem } = await hre.network.connect();

  const [admin, farmer, manufacturer, distributor, retailer] =
    await viem.getWalletClients();

  console.log("========== FOOD TRACEABILITY TEST ==========");
  console.log("Admin:       ", admin.account.address);
  console.log("Farmer:      ", farmer.account.address);
  console.log("Manufacturer:", manufacturer.account.address);
  console.log("Distributor: ", distributor.account.address);
  console.log("Retailer:    ", retailer.account.address);

  // ===== BƯỚC 1: DEPLOY CONTRACT =====
  console.log("\n[BUOC 1] Deploying contract...");
  const contract = await viem.deployContract("FoodTraceability");
  console.log("  Contract deployed tai:", contract.address);

  // ===== BƯỚC 2: THÊM PARTICIPANTS =====
  console.log("\n[BUOC 2] Them participants...");
  await contract.write.addParticipant(
    [farmer.account.address, "Nong Trai Xanh", 1],
    { account: admin.account }
  );
  await contract.write.addParticipant(
    [manufacturer.account.address, "Nha May Sach", 2],
    { account: admin.account }
  );
  await contract.write.addParticipant(
    [distributor.account.address, "Cong Ty Van Tai ABC", 3],
    { account: admin.account }
  );
  await contract.write.addParticipant(
    [retailer.account.address, "Sieu Thi BigC", 4],
    { account: admin.account }
  );
  console.log("  Da them 4 participants thanh cong!");

  // ===== BƯỚC 3: FARMER tạo sản phẩm =====
  console.log("\n[BUOC 3] FARMER: Tao san pham...");
  await contract.write.createProduct(
    ["Ca Phe Arabica", "Bao Loc, Lam Dong, Vietnam", "https://img.meta.com.vn/data/image/2022/11/12/ca-phe-arabica-1.jpg"],
    { account: farmer.account }
  );

  const totalProducts = await contract.read.getTotalProducts();
  const productId = await contract.read.getProductIdByIndex([totalProducts]);
  console.log(`  San pham ID:${productId} da tao - Trang thai: Da gieo trong`);

  // ===== BƯỚC 4: FARMER thu hoạch =====
  console.log("\n[BUOC 4] FARMER: Thu hoach...");
  await contract.write.harvestProduct([productId], { account: farmer.account });
  console.log("  Trang thai: Da thu hoach");

  // ===== BƯỚC 5: MANUFACTURER chế biến =====
  console.log("\n[BUOC 5] MANUFACTURER: Che bien...");
  const expiryDate = BigInt(Math.floor(Date.now() / 1000)) + 180n * 24n * 60n * 60n;
  await contract.write.processProduct([productId, expiryDate], { account: manufacturer.account });
  console.log("  Trang thai: Da che bien - Han su dung do nha may quyet dinh");

  // ===== BƯỚC 6: DISTRIBUTOR vận chuyển =====
  console.log("\n[BUOC 6] DISTRIBUTOR: Van chuyen...");
  await contract.write.shipProduct([productId], { account: distributor.account });
  console.log("  Trang thai: Dang van chuyen");

  // ===== BƯỚC 7: RETAILER nhận hàng + đặt giá =====
  console.log("\n[BUOC 7] RETAILER: Nhan hang va dat gia...");
  const price = parseEther("0.05");
  await contract.write.receiveProduct([productId, price], { account: retailer.account });
  console.log("  Trang thai: Dang ban - Gia: 0.05 ETH");

  // ===== BƯỚC 8: Đọc lịch sử sản phẩm =====
  console.log(`\n===== LICH SU SAN PHAM #${productId} =====`);
  const h = await contract.read.getProductHistory([productId]);
  console.log("Ten san pham:  ", h[0]);
  console.log("Link hinh anh: ", h[1]);
  console.log("Nong dan:      ", h[3]);
  console.log("Dia diem:      ", h[4]);
  console.log("Nha may:       ", h[6]);
  console.log("Phan phoi:     ", h[8]);
  console.log("Sieu thi:      ", h[10]);
  console.log("Gia ban (ETH): ", formatEther(h[12]));
  console.log("Han su dung:   ", new Date(Number(h[13]) * 1000).toLocaleString("vi-VN"));
  console.log("\n HOAN THANH - Toan bo quy trinh test thanh cong!");
}

main()
  .then(() => process.exit(0))
  .catch((err) => { console.error(err); process.exit(1); });
