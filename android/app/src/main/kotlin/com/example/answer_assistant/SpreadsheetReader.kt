package com.example.answer_assistant

import jxl.Workbook
import java.io.File

object SpreadsheetReader {
    fun readXls(path: String): Map<String, Any> {
        val workbook = Workbook.getWorkbook(File(path))
        try {
            val sheet = workbook.getSheet(0)
            val rowCount = sheet.rows
            val colCount = sheet.columns

            if (rowCount <= 0 || colCount <= 0) {
                return mapOf("headers" to emptyList<String>(), "rows" to emptyList<List<String>>())
            }

            val headers = MutableList(colCount) { col ->
                sheet.getCell(col, 0).contents.trim()
            }

            val rows = mutableListOf<List<String>>()
            for (r in 1 until rowCount) {
                val row = MutableList(colCount) { col ->
                    sheet.getCell(col, r).contents.trim()
                }
                rows.add(row)
            }

            return mapOf("headers" to headers, "rows" to rows)
        } finally {
            workbook.close()
        }
    }
}
