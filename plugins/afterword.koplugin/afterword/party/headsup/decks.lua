-- luacheck: no max line length
--[[--
Heads up word decks. Each deck: id, title, lang ("en" or "vi"), and words. Lists written
for Afterword. Words stay short where possible: the shorter the word, the bigger it shows.
Vietnamese is in precomposed (NFC) Unicode with full diacritics.
--]]

return {
    -- English -----------------------------------------------------------------------------
    { id = "animals", title = "Animals", lang = "en", words = {
        "Elephant", "Giraffe", "Penguin", "Kangaroo", "Octopus", "Dolphin", "Crocodile", "Flamingo",
        "Hedgehog", "Sloth", "Panda", "Koala", "Peacock", "Chameleon", "Jellyfish", "Moose",
        "Beaver", "Raccoon", "Owl", "Bat", "Snail", "Butterfly", "Spider", "Shark",
        "Whale", "Seahorse", "Lobster", "Squirrel", "Rabbit", "Turtle", "Camel", "Zebra",
        "Gorilla", "Lion", "Tiger", "Wolf", "Fox", "Polar bear", "Water buffalo", "Rooster",
        "Goat", "Duck", "Eagle", "Mosquito", "Frog", "Horse", "Skunk", "Hippo",
    } },
    { id = "movies", title = "Movies & shows", lang = "en", words = {
        "The Lion King", "Titanic", "Frozen", "Toy Story", "Jurassic Park", "Star Wars", "Finding Nemo", "The Wizard of Oz",
        "Spider-Man", "Batman", "Shrek", "Home Alone", "Jaws", "The Matrix", "Back to the Future", "Squid Game",
        "Friends", "The Simpsons", "SpongeBob", "Stranger Things", "Game of Thrones", "The Office", "Mr. Bean", "Pokémon",
        "Avatar", "Coco", "Up", "Inside Out", "Ghostbusters", "Kung Fu Panda", "Mulan", "Aladdin",
        "The Avengers", "Barbie", "Encanto", "Minions", "Sesame Street", "Doctor Who", "Pinocchio", "Mary Poppins",
        "Top Gun", "Rocky", "E.T.", "Godzilla", "Bluey", "Paw Patrol",
    } },
    { id = "people", title = "Famous people", lang = "en", words = {
        "Albert Einstein", "Taylor Swift", "Michael Jackson", "Leonardo da Vinci", "Cleopatra", "Napoleon", "Abraham Lincoln", "Nelson Mandela",
        "Marie Curie", "Shakespeare", "Mozart", "Beethoven", "Pablo Picasso", "Elvis Presley", "Charlie Chaplin", "Bruce Lee",
        "Jackie Chan", "Serena Williams", "Lionel Messi", "Cristiano Ronaldo", "Michael Jordan", "Wayne Gretzky", "Oprah Winfrey", "Barack Obama",
        "Queen Elizabeth II", "Steve Jobs", "Bill Gates", "Walt Disney", "Frida Kahlo", "Martin Luther King Jr.", "Gandhi", "Isaac Newton",
        "Galileo", "Neil Armstrong", "Amelia Earhart", "Beyoncé", "Lady Gaga", "Celine Dion", "Justin Bieber", "Drake",
        "Terry Fox", "Ryan Reynolds", "Keanu Reeves", "Dolly Parton", "Confucius", "Genghis Khan",
    } },
    { id = "places", title = "Places", lang = "en", words = {
        "Paris", "Eiffel Tower", "Niagara Falls", "Great Wall of China", "Mount Everest", "Sahara Desert", "Amazon rainforest", "Tokyo",
        "New York", "Statue of Liberty", "Grand Canyon", "Antarctica", "Hawaii", "Venice", "Rome", "Colosseum",
        "Pyramids of Giza", "Taj Mahal", "Machu Picchu", "Ha Long Bay", "Sydney Opera House", "London", "Big Ben", "Las Vegas",
        "Hollywood", "Disneyland", "Toronto", "CN Tower", "Vancouver", "Montreal", "Banff", "Rocky Mountains",
        "Iceland", "Hoi An", "Saigon", "Hanoi", "Bangkok", "Seoul", "Mount Fuji", "Stonehenge",
        "Times Square", "Golden Gate Bridge", "North Pole", "The Moon", "Airport", "Hospital", "Zoo", "Beach",
    } },
    { id = "actions", title = "Act it out", lang = "en", words = {
        "Brushing teeth", "Swimming", "Riding a bike", "Juggling", "Fishing", "Skiing", "Surfing", "Playing guitar",
        "Taking a selfie", "Sneezing", "Yawning", "Doing yoga", "Climbing a ladder", "Slurping noodles", "Walking a dog", "Driving a car",
        "Flying a kite", "Sleepwalking", "Dancing", "Boxing", "Typing", "Painting a wall", "Milking a cow", "Changing a diaper",
        "Blowing bubbles", "Ice skating", "Bowling", "Playing golf", "Rowing a boat", "Lifting weights", "Hula hoop", "Playing piano",
        "Shaving", "Knitting", "Shovelling snow", "Opening a stuck jar", "Slipping on ice", "Catching a fly", "Making a bed", "Hailing a taxi",
        "Planting a tree", "Washing dishes", "Singing karaoke", "Playing chess", "Walking on a tightrope", "Popping a balloon",
    } },
    { id = "food", title = "Food", lang = "en", words = {
        "Pizza", "Sushi", "Hamburger", "Phở", "Bánh mì", "Spring rolls", "Poutine", "Maple syrup",
        "Pancakes", "Ice cream", "Chocolate", "Popcorn", "French fries", "Tacos", "Dumplings", "Ramen",
        "Bubble tea", "Watermelon", "Durian", "Mango", "Coconut", "Lemon", "Avocado", "Hot dog",
        "Spaghetti", "Croissant", "Cheese", "Bacon and eggs", "Fried rice", "Curry", "Bún chả", "Cơm tấm",
        "Bánh xèo", "Gỏi cuốn", "Vietnamese iced coffee", "Mooncake", "Doughnut", "Cupcake", "Nanaimo bar", "Butter tart",
        "Salad", "Sandwich", "Peanut butter", "Kimchi", "Dim sum", "Fish sauce",
    } },
    { id = "books", title = "Books & reading", lang = "en", words = {
        "Library card", "Bookmark", "Audiobook", "Dictionary", "Encyclopedia", "Bookworm", "Cliffhanger", "Plot twist",
        "Comic book", "Fairy tale", "Poem", "Novel", "Author", "Chapter", "Table of contents", "Bookstore",
        "E-reader", "Sherlock Holmes", "Pride and Prejudice", "The Little Prince", "Moby-Dick", "Romeo and Juliet", "Charlotte's Web", "Winnie-the-Pooh",
        "Alice in Wonderland", "Anne of Green Gables", "The Hobbit", "Dracula", "Frankenstein", "Don Quixote", "The Hunger Games", "Diary of a Wimpy Kid",
        "The Very Hungry Caterpillar", "Bedtime story", "Book club", "Spoiler", "Page-turner", "Hardcover", "Paperback", "Reading glasses",
        "Best-seller", "Villain", "Happy ending", "Sequel", "Narrator", "Overdue book",
    } },
    { id = "jobs", title = "Jobs", lang = "en", words = {
        "Firefighter", "Astronaut", "Dentist", "Chef", "Pilot", "Teacher", "Nurse", "Police officer",
        "Farmer", "Plumber", "Magician", "Clown", "Lifeguard", "Mail carrier", "Hairdresser", "Photographer",
        "Scientist", "Judge", "Waiter", "Cashier", "Mechanic", "Carpenter", "Electrician", "Librarian",
        "Veterinarian", "Lawyer", "Singer", "DJ", "Barista", "Taxi driver", "Zookeeper", "Fisherman",
        "Baker", "Butcher", "Tailor", "Security guard", "Detective", "Pharmacist", "Architect", "Soldier",
        "Coach", "Referee", "YouTuber", "Programmer", "Bus driver", "Dog walker",
    } },

    -- Tiếng Việt ----------------------------------------------------------------------------
    { id = "vanhoa", title = "Văn hoá Việt", lang = "vi", words = {
        "Tết Nguyên Đán", "Lì xì", "Múa lân", "Áo dài", "Nón lá", "Đàn bầu", "Đàn tranh", "Áo bà ba",
        "Tết Trung thu", "Đèn ông sao", "Chợ nổi", "Xe ôm", "Ca dao", "Truyện Kiều", "Thánh Gióng", "Sơn Tinh Thủy Tinh",
        "Con Rồng cháu Tiên", "Vua Hùng", "Múa rối nước", "Quan họ", "Cải lương", "Vovinam", "Đá cầu", "Ô ăn quan",
        "Bầu cua cá cọp", "Mâm ngũ quả", "Câu đối đỏ", "Hoa mai", "Hoa đào", "Cây nêu", "Pháo hoa", "Đi chùa",
        "Thắp hương", "Ông Công ông Táo", "Chúc Tết", "Xông đất", "Rước đèn", "Áo tứ thân", "Gánh hàng rong", "Xích lô",
        "Trống đồng", "Tò he", "Tranh Đông Hồ", "Cồng chiêng", "Tấm Cám", "Cây tre", "Bàn thờ tổ tiên",
    } },
    { id = "monan", title = "Món ăn Việt", lang = "vi", words = {
        "Phở bò", "Bún chả", "Bún bò Huế", "Bánh mì", "Bánh xèo", "Gỏi cuốn", "Chả giò", "Cơm tấm",
        "Bánh chưng", "Bánh tét", "Bánh cuốn", "Bánh bèo", "Bánh khọt", "Bánh canh", "Hủ tiếu", "Mì Quảng",
        "Cao lầu", "Cá kho tộ", "Thịt kho trứng", "Canh chua", "Rau muống xào tỏi", "Gà luộc", "Xôi gấc", "Chè ba màu",
        "Bánh trung thu", "Cà phê sữa đá", "Trà đá", "Nước mía", "Sinh tố bơ", "Bánh flan", "Bò lúc lắc", "Bò bía",
        "Nem nướng", "Ốc luộc", "Lẩu", "Cháo gà", "Bún riêu", "Bánh đa cua", "Nước mắm", "Sầu riêng",
        "Măng cụt", "Chôm chôm", "Thanh long", "Bánh bao", "Trứng vịt lộn", "Bánh da lợn", "Kem dừa",
    } },
    { id = "convat", title = "Con vật", lang = "vi", words = {
        "Mèo", "Chó", "Trâu", "Bò", "Heo", "Gà trống", "Vịt", "Voi",
        "Hổ", "Khỉ", "Rắn", "Rồng", "Cá sấu", "Rùa", "Thỏ", "Ngựa",
        "Dê", "Cừu", "Chuột", "Sóc", "Gấu trúc", "Hươu cao cổ", "Ngựa vằn", "Chim cánh cụt",
        "Cá heo", "Cá voi", "Cá mập", "Bạch tuộc", "Cua", "Tôm", "Ốc sên", "Bươm bướm",
        "Ong", "Kiến", "Muỗi", "Nhện", "Ếch", "Cú mèo", "Con công", "Đại bàng",
        "Lạc đà", "Chuột túi", "Sư tử", "Tê giác", "Hà mã", "Dơi", "Gián",
    } },
    { id = "hanhdong", title = "Diễn tả hành động", lang = "vi", words = {
        "Đánh răng", "Bơi lội", "Đạp xe", "Câu cá", "Nấu cơm", "Rửa bát", "Quét nhà", "Chụp ảnh tự sướng",
        "Hắt hơi", "Ngáp", "Tập yoga", "Leo cây", "Thả diều", "Nhảy dây", "Đá bóng", "Đánh cầu lông",
        "Hát karaoke", "Gói bánh chưng", "Chèo thuyền", "Cưỡi ngựa", "Chạy bộ", "Ngủ gật", "Mặc áo mưa", "Đi xe máy",
        "Ăn phở bằng đũa", "Bóc vỏ tôm", "Gõ bàn phím", "Gọi điện thoại", "Đánh đàn ghi-ta", "Thổi nến sinh nhật", "Lau nhà", "Phơi quần áo",
        "Tưới cây", "Trồng cây", "Cắt tóc", "Trang điểm", "Lái ô tô", "Bế em bé", "Ru em ngủ", "Mặc cả ở chợ",
        "Đánh võ", "Nhảy múa", "Vẽ tranh", "Giặt đồ", "Xâu kim", "Đuổi muỗi",
    } },
    { id = "diadanh", title = "Địa danh", lang = "vi", words = {
        "Hà Nội", "Sài Gòn", "Đà Nẵng", "Huế", "Hội An", "Vịnh Hạ Long", "Sa Pa", "Đà Lạt",
        "Phú Quốc", "Nha Trang", "Vũng Tàu", "Cần Thơ", "Mũi Né", "Hồ Gươm", "Chùa Một Cột", "Văn Miếu",
        "Chợ Bến Thành", "Nhà thờ Đức Bà", "Cầu Rồng", "Cầu Vàng", "Phố cổ Hà Nội", "Động Phong Nha", "Ruộng bậc thang", "Sông Cửu Long",
        "Sông Hồng", "Côn Đảo", "Hà Giang", "Ninh Bình", "Tràng An", "Mộc Châu", "Mũi Cà Mau", "Đảo Lý Sơn",
        "Bà Nà", "Hồ Tây", "Dinh Độc Lập", "Địa đạo Củ Chi", "Núi Bà Đen", "Fansipan", "Quy Nhơn", "Hải Phòng",
        "Thác Bản Giốc", "Hồ Ba Bể", "Đèo Hải Vân", "Chợ Đồng Xuân", "Lăng Khải Định", "Phố đi bộ Nguyễn Huệ",
    } },
}
