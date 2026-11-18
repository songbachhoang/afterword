-- luacheck: no max line length
--[[--
Heads up word decks. Each deck: id, title, lang (every deck is "en"), and words. Lists
written for Afterword. Words stay short where possible: the shorter the word, the bigger it
shows. Accented letters are precomposed (NFC) Unicode.
--]]

return {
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
        "Pizza", "Sushi", "Hamburger", "Pho", "Banh mi", "Spring rolls", "Poutine", "Maple syrup",
        "Pancakes", "Ice cream", "Chocolate", "Popcorn", "French fries", "Tacos", "Dumplings", "Ramen",
        "Bubble tea", "Watermelon", "Durian", "Mango", "Coconut", "Lemon", "Avocado", "Hot dog",
        "Spaghetti", "Croissant", "Cheese", "Bacon and eggs", "Fried rice", "Curry", "Paella", "Burrito",
        "Lasagna", "Falafel", "Vietnamese iced coffee", "Mooncake", "Doughnut", "Cupcake", "Nanaimo bar", "Butter tart",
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
    { id = "sports", title = "Sports", lang = "en", words = {
        "Soccer", "Basketball", "Tennis", "Golf", "Baseball", "Hockey", "Cricket", "Rugby",
        "Volleyball", "Badminton", "Table tennis", "Pickleball", "Marathon", "Sprint", "High jump", "Pole vault",
        "Gymnastics", "Figure skating", "Snowboarding", "Curling", "Bobsled", "Ski jump", "Archery", "Fencing",
        "Judo", "Karate", "Wrestling", "Sumo", "Cycling", "Tour de France", "Formula 1", "Skateboarding",
        "Rock climbing", "Water polo", "Diving", "Rowing", "Sailing", "Horse racing", "Olympics", "World Cup",
        "Super Bowl", "Wimbledon", "Gold medal", "Penalty kick", "Slam dunk", "Hole in one", "Home run", "Hat trick",
    } },
}
