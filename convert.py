import csv
import re
from pathlib import Path


ROOT = Path(__file__).resolve().parent
IMPORT_DIR = ROOT / "import"

MOVIES_DAT = ROOT / "movies.dat"
USERS_DAT = ROOT / "users.dat"
RATINGS_DAT = ROOT / "ratings.dat"

EXPECTED_MOVIES = 3883
EXPECTED_USERS = 6040
EXPECTED_RATINGS = 1_000_209

YEAR_RE = re.compile(r"^(.*?)\s*\((\d{4})\)$")


def convert_movies():
    output = IMPORT_DIR / "movies.csv"
    count = 0
    missing_year = 0

    with open(MOVIES_DAT, "r", encoding="latin-1") as f_in, \
         open(output, "w", newline="", encoding="utf-8") as f_out:

        writer = csv.writer(f_out)
        writer.writerow(["movieId", "title", "year", "genres"])

        for line in f_in:
            movie_id, raw_title, genres = line.rstrip("\r\n").split("::", 2)

            match = YEAR_RE.match(raw_title)

            if match:
                title = match.group(1)
                year = match.group(2)
            else:
                title = raw_title
                year = ""
                missing_year += 1

            writer.writerow([movie_id, title, year, genres])
            count += 1

    return count, missing_year


def convert_users():
    output = IMPORT_DIR / "users.csv"
    count = 0

    with open(USERS_DAT, "r", encoding="latin-1") as f_in, \
         open(output, "w", newline="", encoding="utf-8") as f_out:

        writer = csv.writer(f_out)
        writer.writerow(["userId", "gender", "age", "occupation"])

        for line in f_in:
            user_id, gender, age, occupation, zip_code = \
                line.rstrip("\r\n").split("::", 4)

            writer.writerow([user_id, gender, age, occupation])
            count += 1

    return count


def convert_ratings():
    output = IMPORT_DIR / "ratings.csv"
    count = 0

    with open(RATINGS_DAT, "r", encoding="latin-1") as f_in, \
         open(output, "w", newline="", encoding="utf-8") as f_out:

        writer = csv.writer(f_out)
        writer.writerow(["userId", "movieId", "rating", "timestamp"])

        for line in f_in:
            user_id, movie_id, rating, timestamp = \
                line.rstrip("\r\n").split("::", 3)

            writer.writerow([user_id, movie_id, rating, timestamp])
            count += 1

    return count


def print_status(name, actual, expected):
    status = "OK" if actual == expected else "УВАГА"
    print(f"{name}: {actual} (очікується {expected}) [{status}]")


def main():
    IMPORT_DIR.mkdir(exist_ok=True)

    movies, missing_year = convert_movies()
    users = convert_users()
    ratings = convert_ratings()

    print("Конвертацію завершено.")
    print_status("movies.csv", movies, EXPECTED_MOVIES)
    print_status("users.csv", users, EXPECTED_USERS)
    print_status("ratings.csv", ratings, EXPECTED_RATINGS)
    print(f"Фільмів без розпізнаного року: {missing_year}")
    print(f"CSV-файли збережено у: {IMPORT_DIR}")


if __name__ == "__main__":
    main()