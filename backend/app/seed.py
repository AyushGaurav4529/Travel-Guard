"""SAMPLE data for demonstration. Names, prices, hours and popularity values are
illustrative and unverified. Replace them before a public launch."""
from .db import transaction

# city, name, category, cost, minutes, indoor, open, close, popularity, lat, lon
PLACES = [
    # Jaipur
    ("Jaipur", "City Palace", "history", 200, 120, 0, 570, 1020, 5, 26.9258, 75.8237),
    ("Jaipur", "Hawa Mahal", "history", 50, 60, 0, 540, 1020, 5, 26.9239, 75.8267),
    ("Jaipur", "Albert Hall Museum", "culture", 50, 90, 1, 540, 1020, 3, 26.9117, 75.8194),
    ("Jaipur", "Jawahar Kala Kendra", "culture", 0, 75, 1, 600, 1080, 2, 26.8803, 75.8070),
    ("Jaipur", "Johari Bazaar walk", "shopping", 0, 90, 0, 660, 1260, 4, 26.9196, 75.8260),
    ("Jaipur", "Amber Fort", "history", 100, 150, 0, 480, 1050, 5, 26.9855, 75.8513),
    ("Jaipur", "Birla Mandir", "spiritual", 0, 45, 1, 360, 1260, 4, 26.8922, 75.8153),
    ("Jaipur", "Central Park", "nature", 0, 60, 0, 300, 1260, 3, 26.9056, 75.8065),
    # Agra
    ("Agra", "Taj Mahal", "history", 50, 150, 0, 390, 1080, 5, 27.1751, 78.0421),
    ("Agra", "Agra Fort", "history", 50, 120, 0, 390, 1080, 4, 27.1795, 78.0211),
    ("Agra", "Taj Museum", "culture", 0, 45, 1, 540, 1020, 2, 27.1744, 78.0425),
    ("Agra", "Mehtab Bagh", "nature", 25, 60, 0, 360, 1080, 3, 27.1800, 78.0422),
    ("Agra", "Sadar Bazaar street food", "food", 200, 90, 0, 660, 1320, 4, 27.1612, 78.0110),
    ("Agra", "Marble Inlay Craft Gallery", "shopping", 0, 60, 1, 570, 1140, 2, 27.1636, 78.0392),
    # Delhi
    ("Delhi", "National Museum", "culture", 20, 120, 1, 600, 1080, 3, 28.6118, 77.2195),
    ("Delhi", "Lodhi Garden", "nature", 0, 75, 0, 360, 1200, 3, 28.5933, 77.2197),
    ("Delhi", "Chandni Chowk food walk", "food", 300, 120, 0, 600, 1260, 5, 28.6506, 77.2303),
    ("Delhi", "Red Fort", "history", 50, 120, 0, 570, 990, 5, 28.6562, 77.2410),
    ("Delhi", "National Crafts Museum", "culture", 20, 90, 1, 600, 1080, 2, 28.6134, 77.2423),
    ("Delhi", "Lotus Temple", "spiritual", 0, 60, 1, 540, 1050, 4, 28.5535, 77.2588),
    ("Delhi", "Dilli Haat", "shopping", 30, 90, 0, 630, 1320, 4, 28.5733, 77.2075),
    # Udaipur
    ("Udaipur", "City Palace Udaipur", "history", 300, 150, 0, 570, 1050, 5, 24.5764, 73.6835),
    ("Udaipur", "Bagore Ki Haveli Museum", "culture", 60, 75, 1, 570, 1140, 3, 24.5798, 73.6808),
    ("Udaipur", "Vintage Car Museum", "culture", 250, 60, 1, 540, 1200, 3, 24.5724, 73.6931),
    ("Udaipur", "Saheliyon Ki Bari", "nature", 10, 60, 0, 540, 1140, 4, 24.6033, 73.6852),
    ("Udaipur", "Jagdish Temple", "spiritual", 0, 45, 1, 330, 1260, 4, 24.5795, 73.6837),
    ("Udaipur", "Fateh Sagar Lake walk", "nature", 0, 75, 0, 360, 1320, 4, 24.6010, 73.6725),
    # Mumbai
    ("Mumbai", "Gateway of India", "history", 0, 60, 0, 300, 1380, 5, 18.9220, 72.8347),
    ("Mumbai", "CSMVS Museum", "culture", 150, 120, 1, 615, 1080, 4, 18.9269, 72.8325),
    ("Mumbai", "Marine Drive promenade", "nature", 0, 75, 0, 300, 1380, 5, 18.9432, 72.8235),
    ("Mumbai", "Colaba Causeway", "shopping", 0, 90, 0, 600, 1320, 4, 18.9154, 72.8295),
    ("Mumbai", "Jehangir Art Gallery", "culture", 0, 60, 1, 660, 1140, 3, 18.9275, 72.8317),
    ("Mumbai", "Khau Galli street food", "food", 250, 75, 0, 720, 1350, 4, 18.9322, 72.8264),
    # Varanasi
    ("Varanasi", "Kashi Vishwanath Corridor", "spiritual", 0, 90, 0, 240, 1320, 5, 25.3109, 83.0107),
    ("Varanasi", "Dashashwamedh Ghat", "culture", 0, 90, 0, 300, 1320, 5, 25.3069, 83.0103),
    ("Varanasi", "Sarnath Archaeological Museum", "history", 20, 90, 1, 540, 1020, 3, 25.3762, 83.0227),
    ("Varanasi", "Bharat Kala Bhavan Museum", "culture", 20, 75, 1, 630, 1020, 2, 25.2677, 82.9913),
    ("Varanasi", "Godowlia food trail", "food", 200, 75, 0, 540, 1260, 4, 25.3088, 83.0056),
    # Bengaluru
    ("Bengaluru", "Lalbagh Botanical Garden", "nature", 30, 90, 0, 360, 1140, 4, 12.9507, 77.5848),
    ("Bengaluru", "Visvesvaraya Science Museum", "culture", 85, 120, 1, 570, 1080, 4, 12.9752, 77.5964),
    ("Bengaluru", "National Gallery of Modern Art", "culture", 20, 90, 1, 660, 1080, 2, 12.9896, 77.5880),
    ("Bengaluru", "Cubbon Park", "nature", 0, 75, 0, 360, 1140, 4, 12.9763, 77.5929),
    ("Bengaluru", "VV Puram Food Street", "food", 250, 90, 0, 1020, 1380, 5, 12.9489, 77.5754),
    # Kochi
    ("Kochi", "Fort Kochi beach & nets", "history", 0, 75, 0, 360, 1260, 5, 9.9658, 76.2421),
    ("Kochi", "Mattancherry Dutch Palace", "history", 10, 60, 1, 600, 1020, 3, 9.9583, 76.2594),
    ("Kochi", "Kerala Folklore Museum", "culture", 200, 90, 1, 540, 1080, 3, 9.9327, 76.2989),
    ("Kochi", "Jew Town Spice Market", "shopping", 0, 75, 0, 570, 1140, 4, 9.9577, 76.2602),
]
# city, service, unit, low, high
PRICES = [
    # Jaipur
    ("Jaipur", "Auto-rickshaw, short city ride", "ride", 100, 200),
    ("Jaipur", "Local guide, half day", "booking", 400, 600),
    ("Jaipur", "Cab, airport to old city", "ride", 350, 550),
    ("Jaipur", "Traditional Rajasthani thali", "person", 250, 450),
    # Agra
    ("Agra", "Auto-rickshaw, station to Taj area", "ride", 120, 220),
    ("Agra", "Local guide, half day", "booking", 500, 800),
    ("Agra", "Battery shuttle, Shilpgram to Taj gate", "person", 10, 20),
    # Delhi
    ("Delhi", "Cycle-rickshaw, old city ride", "ride", 50, 150),
    ("Delhi", "Street food meal", "person", 100, 300),
    ("Delhi", "Airport Express Metro", "person", 60, 80),
    ("Delhi", "Auto-rickshaw, 5 km metered ride", "ride", 70, 120),
    # Udaipur
    ("Udaipur", "Auto-rickshaw, old city ride", "ride", 80, 150),
    ("Udaipur", "Lake Pichola shared boat ride", "person", 250, 450),
    ("Udaipur", "Local heritage guide, half day", "booking", 450, 750),
    # Mumbai
    ("Mumbai", "Kaali-Peeli taxi, 5 km metered ride", "ride", 90, 140),
    ("Mumbai", "Elephanta Caves ferry (round trip)", "person", 220, 300),
    ("Mumbai", "Street food & vada pav snack", "person", 80, 200),
    # Varanasi
    ("Varanasi", "Shared sunrise boat on Ganga", "person", 150, 300),
    ("Varanasi", "Private rowboat, 1 hour", "booking", 600, 1000),
    ("Varanasi", "E-rickshaw, station to ghats", "ride", 60, 120),
    # Bengaluru
    ("Bengaluru", "Auto-rickshaw, 5 km metered ride", "ride", 80, 130),
    ("Bengaluru", "Namma Metro airport/city pass", "person", 40, 90),
    ("Bengaluru", "South Indian filter coffee & breakfast", "person", 100, 220),
    # Kochi
    ("Kochi", "Auto-rickshaw, Fort Kochi local hop", "ride", 50, 100),
    ("Kochi", "Ro-Ro / state water ferry", "person", 10, 30),
    ("Kochi", "Kathakali evening cultural show", "person", 350, 500),
]


def seed(path: str) -> int:
    added = 0
    with transaction(path) as conn:
        for row in PLACES:
            if not conn.execute("SELECT 1 FROM places WHERE city=? AND name=?", row[:2]).fetchone():
                conn.execute(
                    "INSERT INTO places(city,name,category,cost,minutes,indoor,open_min,"
                    "close_min,popularity,latitude,longitude,is_sample) "
                    "VALUES(?,?,?,?,?,?,?,?,?,?,?,1)", row)
                added += 1
        for row in PRICES:
            if not conn.execute("SELECT 1 FROM prices WHERE city=? AND service=?",
                                row[:2]).fetchone():
                conn.execute("INSERT INTO prices(city,service,unit,low,high,is_sample) "
                             "VALUES(?,?,?,?,?,1)", row)
                added += 1
    return added
