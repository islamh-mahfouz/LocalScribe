import unittest

from Helpers import jaistranslate as jais


class VocabularyTests(unittest.TestCase):
    def test_technical_terms(self):
        self.assertEqual(jais.normalize("بايثون وإن إت إن"), "Python و n8n")

    def test_quarter_to(self):
        self.assertEqual(
            jais.times("خلّيها الساعة ستة إلا ربع بدل خمسة ونص."),
            "خلّيها الساعة 5:45 بدل 5:30.",
        )

    def test_midnight_wrap(self):
        self.assertEqual(jais.times("الساعة واحدة إلا ربع"), "الساعة 12:45")

    def test_do_not_change_price(self):
        price = "الاجتماع تكلفته خمسة ونص جنيه"
        self.assertEqual(jais.times(price), price)

    def test_preserve_identifiers(self):
        command = "غيّر اسم draft_v2.py لـ review.py وسيب n8n زي ما هو."
        self.assertEqual(jais.normalize(command), command)
