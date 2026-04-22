// SPDX-License-Identifier: MIT
pragma solidity >=0.4.22 <0.9.0;

contract FoodTraceability {

    // ========================================
    // PHẦN 1: ĐỊNH NGHĨA CẤU TRÚC DỮ LIỆU
    // ========================================

    // Các vai trò trong hệ thống - mỗi tài khoản chỉ mang một vai trò duy nhất
    enum Role { 
        Admin,          // 0 - Quản trị viên, có quyền thêm/xóa người tham gia
        Farmer,         // 1 - Nông dân, tạo và thu hoạch sản phẩm
        Manufacturer,   // 2 - Nhà máy, nhận và chế biến sản phẩm
        Distributor,    // 3 - Nhà phân phối, vận chuyển sản phẩm
        Retailer        // 4 - Siêu thị, nhận hàng và đặt giá bán
    }

    // Các trạng thái sản phẩm - chỉ tiến về phía trước, không quay lại
    enum State {
        Planted,        // 0 - Đã gieo trồng
        Harvested,      // 1 - Đã thu hoạch
        Processed,      // 2 - Đã chế biến
        Shipped,        // 3 - Đang vận chuyển
        Received,       // 4 - Đã nhận hàng
        ForSale         // 5 - Đang bán, sẵn sàng cho người tiêu dùng
    }

    // Thông tin của mỗi người tham gia trong hệ thống
    struct Participant {
        address account;    // Địa chỉ ví Ethereum của người tham gia
        string name;        // Tên công ty hoặc cá nhân
        Role role;          // Vai trò được gán bởi Admin
        bool isActive;      // true = đang hoạt động, false = đã bị thu hồi quyền
    }

    // Thông tin đầy đủ của một sản phẩm xuyên suốt chuỗi cung ứng
    struct Product {
        uint256 id;             // Mã định danh dạng ddmmyyyy + số thứ tự trong ngày (vd: 18042026001)
        string name;            // Tên sản phẩm, ví dụ "Cà phê Arabica"
        string imageURI;        // Đường dẫn ảnh sản phẩm (IPFS hoặc URL thông thường)
        State currentState;     // Trạng thái hiện tại của sản phẩm

        // --- Giai đoạn trồng trọt ---
        address farmer;         // Địa chỉ ví của nông dân đã tạo sản phẩm
        uint256 plantedDate;    // Thời điểm gieo trồng (Unix timestamp)
        string farmLocation;    // Vị trí trang trại (tọa độ GPS hoặc địa chỉ)

        // --- Giai đoạn chế biến ---
        address manufacturer;   // Địa chỉ ví của nhà máy chế biến
        uint256 processedDate;  // Thời điểm chế biến (Unix timestamp)
        uint256 expiryDate;     // Hạn sử dụng do nhà máy quyết định (Unix timestamp)

        // --- Giai đoạn vận chuyển ---
        address distributor;    // Địa chỉ ví của nhà phân phối
        uint256 shippedDate;    // Thời điểm bắt đầu vận chuyển (Unix timestamp)

        // --- Giai đoạn bán lẻ ---
        address retailer;       // Địa chỉ ví của siêu thị nhận hàng
        uint256 receivedDate;   // Thời điểm nhận hàng (Unix timestamp)
        uint256 price;          // Giá bán tính bằng Wei
    }

    // ========================================
    // PHẦN 2: BIẾN TRẠNG THÁI (STATE VARIABLES)
    // ========================================

    address public admin;               // Địa chỉ của quản trị viên, được gán lúc deploy
    uint256 public productCounter = 0;  // Bộ đếm sản phẩm, tăng 1 mỗi khi tạo sản phẩm mới

    mapping(address => Participant) public participants; // Tra cứu thông tin người tham gia theo địa chỉ ví
    mapping(uint256 => Product) public products;         // Tra cứu thông tin sản phẩm theo ID
    uint256[] private productIds;                        // Danh sách ID theo thứ tự tạo để hỗ trợ duyệt
    mapping(uint256 => uint256) private dailyProductSequence; // dateKey(ddmmyyyy) => số thứ tự trong ngày

    // ========================================
    // PHẦN 3: EVENTS (SỰ KIỆN)
    // ========================================

    // Phát ra khi Admin thêm một người tham gia mới vào hệ thống
    event ParticipantAdded(
        address indexed account,    // Địa chỉ ví được thêm
        string name,                // Tên người tham gia
        Role role                   // Vai trò được gán
    );

    // Phát ra khi Admin thu hồi quyền của một người tham gia
    event ParticipantRemoved(address indexed account);

    // Phát ra khi một sản phẩm mới được tạo bởi Farmer
    event ProductCreated(
        uint256 indexed productId,  // ID của sản phẩm vừa tạo
        string name,                // Tên sản phẩm
        address indexed farmer,     // Địa chỉ nông dân tạo sản phẩm
        uint256 timestamp           // Thời điểm tạo
    );

    // Phát ra khi Farmer đánh dấu sản phẩm đã thu hoạch
    event ProductHarvested(
        uint256 indexed productId,
        uint256 timestamp
    );

    // Phát ra khi Manufacturer xác nhận chế biến sản phẩm
    event ProductProcessed(
        uint256 indexed productId,
        address indexed manufacturer,
        uint256 expiryDate,
        uint256 timestamp
    );

    // Phát ra khi Distributor bắt đầu vận chuyển sản phẩm
    event ProductShipped(
        uint256 indexed productId,
        address indexed distributor,
        uint256 timestamp
    );

    // Phát ra khi Retailer nhận hàng và công bố giá bán
    event ProductReceived(
        uint256 indexed productId,
        address indexed retailer,
        uint256 price,
        uint256 timestamp
    );

    // ========================================
    // PHẦN 4: MODIFIERS (KIỂM TRA QUYỀN)
    // ========================================

    // Chặn mọi lời gọi không phải từ địa chỉ admin
    modifier onlyAdmin() {
        require(
            msg.sender == admin, 
            "Chi admin moi duoc thuc hien hanh dong nay"
        );
        _;
    }

    // Chặn lời gọi nếu người gọi không có vai trò yêu cầu hoặc tài khoản chưa kích hoạt
    modifier onlyRole(Role _role) {
        require(
            participants[msg.sender].isActive,          // Tài khoản phải đang hoạt động
            "Tai khoan chua duoc kich hoat"
        );
        require(
            participants[msg.sender].role == _role,     // Vai trò phải khớp
            "Ban khong co quyen thuc hien hanh dong nay"
        );
        _;
    }

    // Đảm bảo ID sản phẩm hợp lệ (đã tồn tại trong mapping)
    modifier productExists(uint256 _productId) {
        require(
            products[_productId].id != 0,
            "San pham khong ton tai"
        );
        _;
    }

    // ========================================
    // PHẦN 5: CONSTRUCTOR
    // ========================================

    constructor() {
        admin = msg.sender; // Người deploy contract trở thành admin

        // Tự động đăng ký admin vào danh sách participants ngay khi deploy
        participants[admin] = Participant({
            account: admin,
            name: "System Administrator",
            role: Role.Admin,
            isActive: true
        });

        emit ParticipantAdded(admin, "System Administrator", Role.Admin);
    }

    // ========================================
    // PHẦN 6: QUẢN LÝ NGƯỜI THAM GIA
    // ========================================

    // Admin thêm một tài khoản mới với vai trò cụ thể vào hệ thống
    function addParticipant(
        address _account,       // Địa chỉ ví cần thêm
        string memory _name,    // Tên người tham gia
        Role _role              // Vai trò được gán
    ) public onlyAdmin {
        require(
            _account != address(0),         // Không chấp nhận địa chỉ rỗng (0x000...)
            "Dia chi khong hop le"
        );
        require(
            !participants[_account].isActive, // Không cho phép thêm trùng
            "Nguoi nay da ton tai trong he thong"
        );

        participants[_account] = Participant({
            account: _account,
            name: _name,
            role: _role,
            isActive: true
        });

        emit ParticipantAdded(_account, _name, _role);
    }

    // Admin thu hồi quyền của một tài khoản (không xóa dữ liệu, chỉ set isActive = false)
    function removeParticipant(address _account) public onlyAdmin {
        require(
            participants[_account].isActive,    // Tài khoản phải đang tồn tại và kích hoạt
            "Nguoi nay khong ton tai"
        );
        require(
            _account != admin,                  // Không được thu hồi quyền của chính admin
            "Khong the xoa admin"
        );

        // Kiểm tra thêm: tài khoản đã tham gia vào sản phẩm nào chưa
        (bool removable, string memory reason) = canRemoveParticipant(_account);
        require(removable, reason);

        participants[_account].isActive = false; // Vô hiệu hóa tài khoản
        emit ParticipantRemoved(_account);
    }

    // Duyệt toàn bộ sản phẩm để kiểm tra xem tài khoản có liên quan đến sản phẩm nào không
    // Nếu có thì không cho phép thu hồi, nhằm bảo toàn tính toàn vẹn lịch sử truy xuất
    function canRemoveParticipant(address _account)
        public
        view
        returns (bool, string memory)
    {
        for (uint256 i = 0; i < productIds.length; i++) {
            Product storage product = products[productIds[i]];

            if (product.farmer == _account) {
                return (false, "Khong the thu hoi: tai khoan da tao san pham");
            }
            if (product.manufacturer == _account) {
                return (false, "Khong the thu hoi: tai khoan da che bien san pham");
            }
            if (product.distributor == _account) {
                return (false, "Khong the thu hoi: tai khoan da van chuyen san pham");
            }
            if (product.retailer == _account) {
                return (false, "Khong the thu hoi: tai khoan da nhan/ban san pham");
            }
        }

        return (true, ""); // Không liên quan đến sản phẩm nào, có thể thu hồi
    }

    // Trả về thông tin cơ bản của một người tham gia theo địa chỉ ví
    function getParticipant(address _account) 
        public 
        view 
        returns (
            string memory name,
            Role role,
            bool isActive
        ) 
    {
        Participant memory p = participants[_account]; // Đọc từ mapping vào bộ nhớ tạm
        return (p.name, p.role, p.isActive);
    }

    // ========================================
    // PHẦN 7: QUẢN LÝ SẢN PHẨM
    // ========================================

    // Farmer tạo sản phẩm mới ở trạng thái ban đầu Planted
    function createProduct(
        string memory _name,            // Tên sản phẩm
        string memory _farmLocation,    // Vị trí trang trại
        string memory _imageURI         // Đường dẫn ảnh sản phẩm
    ) public onlyRole(Role.Farmer) returns (uint256) {

        productCounter++; // Tổng số sản phẩm đã tạo
        uint256 newProductId = _buildProductId(block.timestamp);

        // Khởi tạo toàn bộ thông tin sản phẩm, các trường chưa có dữ liệu gán về 0 hoặc address(0)
        products[newProductId] = Product({
            id: newProductId,
            name: _name,
            imageURI: _imageURI,
            currentState: State.Planted,    // Bắt đầu ở trạng thái gieo trồng
            farmer: msg.sender,             // Ghi nhận địa chỉ nông dân tạo sản phẩm
            plantedDate: block.timestamp,   // Ghi nhận thời điểm tạo theo giờ blockchain
            farmLocation: _farmLocation,
            manufacturer: address(0),       // Chưa có nhà máy, gán địa chỉ rỗng
            processedDate: 0,
            expiryDate: 0,
            distributor: address(0),        // Chưa có nhà phân phối
            shippedDate: 0,
            retailer: address(0),           // Chưa có siêu thị
            receivedDate: 0,
            price: 0                        // Chưa có giá bán
        });

        productIds.push(newProductId);

        emit ProductCreated(newProductId, _name, msg.sender, block.timestamp);

        return newProductId; // Trả về ID của sản phẩm vừa tạo
    }

    // Farmer xác nhận đã thu hoạch sản phẩm - chuyển trạng thái từ Planted → Harvested
    function harvestProduct(uint256 _productId) 
        public 
        onlyRole(Role.Farmer)
        productExists(_productId)
    {
        Product storage product = products[_productId]; // Lấy tham chiếu trực tiếp để ghi vào storage

        require(
            product.farmer == msg.sender,               // Chỉ nông dân tạo sản phẩm mới được thu hoạch
            "Ban khong phai nguoi trong san pham nay"
        );
        require(
            product.currentState == State.Planted,      // Chỉ thu hoạch khi đang ở trạng thái Planted
            "San pham khong o trang thai Planted"
        );

        product.currentState = State.Harvested;         // Cập nhật trạng thái
        emit ProductHarvested(_productId, block.timestamp);
    }

    // Manufacturer nhận sản phẩm đã thu hoạch và chế biến - chuyển trạng thái Harvested → Processed
    function processProduct(uint256 _productId, uint256 _expiryDate) 
        public 
        onlyRole(Role.Manufacturer)
        productExists(_productId)
    {
        Product storage product = products[_productId];

        require(
            product.currentState == State.Harvested,    // Chỉ chế biến khi sản phẩm đã thu hoạch
            "San pham chua thu hoach"
        );
        require(
            _expiryDate > block.timestamp,
            "Han su dung phai lon hon thoi diem hien tai"
        );

        product.manufacturer = msg.sender;              // Ghi nhận nhà máy thực hiện chế biến
        product.processedDate = block.timestamp;        // Ghi nhận thời điểm chế biến
        product.expiryDate = _expiryDate;               // Nhà máy quyết định hạn sử dụng
        product.currentState = State.Processed;

        emit ProductProcessed(_productId, msg.sender, _expiryDate, block.timestamp);
    }

    // Distributor nhận sản phẩm đã chế biến để vận chuyển - chuyển trạng thái Processed → Shipped
    function shipProduct(uint256 _productId) 
        public 
        onlyRole(Role.Distributor)
        productExists(_productId)
    {
        Product storage product = products[_productId];

        require(
            product.currentState == State.Processed,    // Chỉ vận chuyển khi đã chế biến xong
            "San pham chua che bien"
        );

        product.distributor = msg.sender;               // Ghi nhận nhà phân phối vận chuyển
        product.shippedDate = block.timestamp;          // Ghi nhận thời điểm bắt đầu vận chuyển
        product.currentState = State.Shipped;

        emit ProductShipped(_productId, msg.sender, block.timestamp);
    }

    // Retailer xác nhận đã nhận hàng và đặt giá bán - chuyển trạng thái Shipped → ForSale
    function receiveProduct(
        uint256 _productId,
        uint256 _price      // Giá bán tính bằng Wei
    ) 
        public 
        onlyRole(Role.Retailer)
        productExists(_productId)
    {
        Product storage product = products[_productId];

        require(
            product.currentState == State.Shipped,  // Chỉ nhận khi đang trong trạng thái vận chuyển
            "San pham chua van chuyen"
        );
        require(
            _price > 0,                             // Giá bán phải lớn hơn 0
            "Gia phai lon hon 0"
        );

        product.retailer = msg.sender;              // Ghi nhận siêu thị nhận hàng
        product.receivedDate = block.timestamp;     // Ghi nhận thời điểm nhận hàng
        product.price = _price;                     // Lưu giá bán
        product.currentState = State.ForSale;       // Sản phẩm sẵn sàng bán cho người tiêu dùng

        emit ProductReceived(_productId, msg.sender, _price, block.timestamp);
    }

    // ========================================
    // PHẦN 8: XEM LỊCH SỬ SẢN PHẨM (PUBLIC)
    // ========================================

    // Trả về toàn bộ lịch sử của một sản phẩm - bất kỳ ai cũng có thể gọi (người tiêu dùng tra cứu)
    function getProductHistory(uint256 _productId) 
        public 
        view 
        productExists(_productId)
        returns (
            string memory name,
            string memory imageURI,
            State currentState,
            string memory farmerName,
            string memory farmLocation,
            uint256 plantedDate,
            string memory manufacturerName,
            uint256 processedDate,
            string memory distributorName,
            uint256 shippedDate,
            string memory retailerName,
            uint256 receivedDate,
            uint256 price,
            uint256 expiryDate
        ) 
    {
        Product memory product = products[_productId]; // Đọc sản phẩm vào bộ nhớ tạm (tiết kiệm gas hơn storage)

        return (
            product.name,
            product.imageURI,
            product.currentState,
            participants[product.farmer].name,          // Tra tên nông dân qua địa chỉ ví
            product.farmLocation,
            product.plantedDate,
            participants[product.manufacturer].name,    // Tra tên nhà máy qua địa chỉ ví
            product.processedDate,
            participants[product.distributor].name,     // Tra tên nhà phân phối qua địa chỉ ví
            product.shippedDate,
            participants[product.retailer].name,        // Tra tên siêu thị qua địa chỉ ví
            product.receivedDate,
            product.price,
            product.expiryDate
        );
    }

    // Trả về trạng thái hiện tại của sản phẩm theo ID
    function getProductState(uint256 _productId) 
        public 
        view 
        productExists(_productId)
        returns (State) 
    {
        return products[_productId].currentState;
    }

    // Trả về tổng số sản phẩm đã được tạo trong hệ thống
    function getTotalProducts() public view returns (uint256) {
        return productIds.length;
    }

    // Trả về ID sản phẩm theo thứ tự tạo (index bắt đầu từ 1)
    function getProductIdByIndex(uint256 _index) public view returns (uint256) {
        require(
            _index > 0 && _index <= productIds.length,
            "Chi so san pham khong hop le"
        );
        return productIds[_index - 1];
    }

    // ========================================
    // PHẦN 9: HELPER FUNCTIONS
    // ========================================

    // Chuyển giá trị State enum sang chuỗi văn bản tiếng Việt để hiển thị
    function stateToString(State _state) 
        public 
        pure 
        returns (string memory) 
    {
        if (_state == State.Planted) return "Da gieo trong";
        if (_state == State.Harvested) return "Da thu hoach";
        if (_state == State.Processed) return "Da che bien";
        if (_state == State.Shipped) return "Dang van chuyen";
        if (_state == State.Received) return "Da nhan hang";
        if (_state == State.ForSale) return "Dang ban";
        return "Khong xac dinh";
    }

    // Chuyển giá trị Role enum sang chuỗi văn bản tiếng Việt để hiển thị
    function roleToString(Role _role) 
        public 
        pure 
        returns (string memory) 
    {
        if (_role == Role.Admin) return "Quan tri vien";
        if (_role == Role.Farmer) return "Nong dan";
        if (_role == Role.Manufacturer) return "Nha may";
        if (_role == Role.Distributor) return "Nha phan phoi";
        if (_role == Role.Retailer) return "Sieu thi";
        return "Khong xac dinh";
    }

    // Tạo ID sản phẩm theo định dạng: ddmmyyyy + xxx (xxx là số thứ tự trong ngày)
    function _buildProductId(uint256 timestamp) internal returns (uint256) {
        uint256 dateKey = _buildDateKey(timestamp);
        uint256 sequence = dailyProductSequence[dateKey] + 1;

        require(sequence <= 999, "Vuot qua 999 san pham trong ngay");

        dailyProductSequence[dateKey] = sequence;
        return dateKey * 1000 + sequence;
    }

    // dateKey ở dạng ddmmyyyy, ví dụ 18042026
    function _buildDateKey(uint256 timestamp) internal pure returns (uint256) {
        (uint256 year, uint256 month, uint256 day) = _timestampToDate(timestamp);
        return day * 1000000 + month * 10000 + year;
    }

    // Chuyển Unix timestamp sang ngày/tháng/năm
    function _timestampToDate(uint256 timestamp)
        internal
        pure
        returns (uint256 year, uint256 month, uint256 day)
    {
        uint256 __days = timestamp / 86400;
        return _daysToDate(__days);
    }

    // Thuật toán chuyển số ngày sang ngày dương lịch (Gregorian)
    function _daysToDate(uint256 _days)
        internal
        pure
        returns (uint256 year, uint256 month, uint256 day)
    {
        int256 __days = int256(_days);

        int256 L = __days + 68569 + 2440588;
        int256 N = (4 * L) / 146097;
        L = L - (146097 * N + 3) / 4;
        int256 _year = (4000 * (L + 1)) / 1461001;
        L = L - (1461 * _year) / 4 + 31;
        int256 _month = (80 * L) / 2447;
        int256 _day = L - (2447 * _month) / 80;
        L = _month / 11;
        _month = _month + 2 - 12 * L;
        _year = 100 * (N - 49) + _year + L;

        year = uint256(_year);
        month = uint256(_month);
        day = uint256(_day);
    }
}
