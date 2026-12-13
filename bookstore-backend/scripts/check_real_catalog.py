"""Validate the bibliographic manifest and its shared frontend category registry."""
from collections import Counter
from decimal import Decimal
from pathlib import Path
import json
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
manifest = json.loads((ROOT / 'data/real_book_catalog.json').read_text(encoding='utf-8'))
categories = manifest['categories']
labels = {category['id']: category['name'] for category in categories}
assert len(labels) == len(categories) == len(set(labels.values())) == 16
assert categories == json.loads((ROOT.parent / 'bookstore-frontend/src/categories.json').read_text(encoding='utf-8'))
books = manifest['books']
assert len(books) == len({book['isbn'] for book in books})
for book in books:
    isbn = book['isbn']
    assert len(isbn) == 13 and isbn.isdigit()
    assert sum(int(c) * (1 if index % 2 == 0 else 3) for index, c in enumerate(isbn)) % 10 == 0, isbn
    assert 1 <= len(book['authors']) <= 4 and len(set(book['authors'])) == len(book['authors']), isbn
    assert all(0 < len(author) <= 100 for author in book['authors']), isbn
    assert 0 < len(book['title']) <= 255 and book['publisher'], isbn
    assert Decimal(book['price']) > 0 and Decimal(book['price']).as_tuple().exponent >= -2, isbn
    assert book['source_url'].startswith('https://')
    assert labels[book['category']] in book['keywords'] and book['subcategory'] in book['keywords'], isbn
    assert len(book['keywords']) == len(set(book['keywords'])) <= 10, isbn
    assert all(len(keyword) <= 100 for keyword in book['keywords']), isbn
    assert book['book_type'] == 'SINGLE' or book.get('volumes'), isbn
    assert not book['title'].endswith('丛书') or book.get('volumes'), 'A whole series requires verified volume metadata: ' + isbn
counts = Counter(book['category'] for book in books)
assert all(counts[category] >= 20 for category in labels), counts
sql_path = ROOT.parent / 'bookstore_real_catalog.sql'
before = sql_path.read_bytes()
subprocess.run([sys.executable, str(ROOT / 'scripts/generate_real_catalog.py')], check=True, capture_output=True)
assert before == sql_path.read_bytes(), 'The generated SQL must match the checked-in manifest.'
print(f'PASS {len(books)} unique valid ISBNs, authors, source prices, 16 nonempty categories, keyword limits and reproducible SQL')
