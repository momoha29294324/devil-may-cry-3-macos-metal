// Fabriqué par mac/boutons/table.py : ne pas modifier à la main.
const Patch Patches[] = {
    { 0, 0, 19, 19, Circle, true }, { 19, 0, 19, 19, Triangle, true }, { 40, 0, 19, 19, Square, true },
    { 59, 0, 19, 19, Cross, true }, { 0, 22, 19, 14, R1, true }, { 19, 21, 20, 16, R2, true },
    { 59, 19, 21, 21, Up, true }, { 80, 19, 21, 21, Right, true }, { 100, 19, 21, 21, Down, true },
    { 0, 42, 19, 14, L1, true }, { 19, 41, 20, 16, L2, true }, { 59, 39, 21, 21, Left, true },
    { 9, 60, 18, 19, Create, true }, { 49, 60, 19, 19, Options, true }, { 166, 71, 21, 21, Cross, true },
    { 197, 71, 21, 21, Triangle, true }, { 229, 71, 21, 21, Square, true }, { 3, 39, 41, 18, L1, true },
    { 51, 39, 40, 18, R1, true }, { 457, 336, 22, 21, Circle, false }, { 429, 183, 22, 21, Circle, false },
    { 471, 338, 19, 19, Circle, false }, { 422, 195, 19, 19, Circle, false }, { 392, 336, 19, 19, Circle, false },
    { 347, 179, 19, 19, Circle, false }, { 319, 364, 19, 19, Circle, false }, { 299, 204, 19, 19, Circle, false },
    { 427, 377, 19, 19, Circle, false }, { 406, 183, 19, 19, Circle, false }, { 450, 341, 19, 19, Circle, false },
    { 345, 193, 19, 19, Circle, false }, { 397, 122, 19, 19, Circle, false }, { 303, 349, 19, 19, Circle, false },
    { 399, 123, 19, 19, Circle, false }, { 322, 349, 19, 19, Circle, false }, { 314, 123, 19, 19, Circle, false },
    { 273, 348, 19, 19, Circle, false }, { 401, 122, 19, 19, Circle, false }, { 346, 349, 19, 19, Circle, false },
    { 383, 177, 19, 19, Circle, false }, { 318, 376, 19, 19, Circle, false }, { 354, 123, 19, 19, Circle, false },
    { 299, 349, 19, 19, Circle, false }, { 312, 175, 19, 19, Square, false }, { 379, 348, 19, 19, Circle, false },
    { 470, 116, 19, 19, Square, false }, { 289, 189, 19, 19, Square, false }, { 418, 372, 19, 19, Circle, false },
    { 379, 142, 19, 19, Square, false }, { 481, 117, 19, 19, Square, false }, { 407, 346, 19, 19, Circle, false },
    { 274, 175, 19, 19, Square, false }, { 484, 347, 19, 19, Circle, false }, { 401, 141, 19, 19, Square, false },
    { 393, 189, 19, 19, Square, false }, { 407, 381, 19, 19, Circle, false }, { 368, 110, 19, 19, Square, false },
    { 271, 184, 19, 19, Square, false }, { 374, 347, 19, 19, Circle, false }, { 364, 176, 19, 19, Square, false },
    { 392, 117, 19, 19, Square, false }, { 303, 324, 26, 10, R1, false }, { 400, 321, 19, 19, Circle, false },
    { 288, 121, 19, 19, Circle, false }, { 328, 122, 19, 19, Circle, false }, { 288, 344, 19, 19, Circle, false },
    { 331, 324, 26, 10, R1, false }, { 397, 321, 19, 19, Circle, false }, { 278, 121, 19, 19, Circle, false },
    { 273, 325, 26, 10, R1, false }, { 347, 344, 19, 19, Circle, false }, { 335, 122, 19, 19, Circle, false },
    { 395, 324, 26, 10, R1, false }, { 467, 378, 19, 19, Circle, false }, { 304, 176, 19, 19, Circle, false },
    { 284, 355, 26, 10, R1, false }, { 434, 320, 19, 19, Circle, false }, { 289, 122, 19, 19, Circle, false },
    { 364, 324, 26, 10, R1, false }, { 351, 379, 19, 19, Circle, false }, { 311, 383, 26, 10, R1, false },
    { 358, 385, 19, 19, Circle, false }, { 341, 362, 26, 10, R1, false }, { 392, 366, 19, 19, Circle, false },
    { 352, 370, 26, 10, R1, false }, { 436, 342, 19, 19, Circle, false }, { 356, 346, 26, 10, R1, false },
    { 324, 357, 19, 19, Circle, false }, { 282, 360, 26, 10, R1, false }, { 351, 360, 19, 19, Circle, false },
    { 311, 364, 26, 10, R1, false }, { 337, 361, 19, 19, Circle, false }, { 298, 365, 26, 10, R1, false },
    { 335, 357, 19, 19, Circle, false }, { 323, 336, 26, 10, R1, false }, { 369, 349, 19, 19, Circle, false },
    { 330, 353, 26, 10, R1, false }, { 420, 348, 19, 19, Circle, false }, { 337, 352, 26, 10, R1, false },
    { 316, 359, 19, 19, Circle, false }, { 270, 363, 26, 10, R1, false }, { 326, 349, 19, 19, Circle, false },
    { 290, 352, 26, 10, R1, false }, { 478, 190, 19, 19, Circle, false }, { 339, 292, 19, 19, Circle, false },
    { 383, 293, 19, 19, Circle, false }, { 359, 190, 19, 19, Circle, false }, { 478, 165, 19, 19, Circle, false },
    { 302, 292, 19, 19, Circle, false }, { 385, 293, 19, 19, Circle, false }, { 379, 187, 19, 19, Circle, false },
    { 440, 204, 19, 19, Circle, false }, { 374, 329, 19, 19, Circle, false }, { 448, 164, 19, 19, Circle, false },
    { 339, 292, 19, 19, Circle, false }, { 400, 124, 19, 19, Circle, false }, { 303, 343, 19, 19, Circle, false },
    { 306, 128, 26, 10, R1, false }, { 344, 343, 19, 19, Circle, false }, { 295, 148, 19, 19, Circle, false },
    { 336, 128, 26, 10, R1, false }, { 427, 122, 19, 19, Circle, false }, { 276, 341, 19, 19, Circle, false },
    { 278, 127, 26, 10, R1, false }, { 348, 343, 19, 19, Circle, false }, { 348, 147, 19, 19, Circle, false },
    { 397, 126, 26, 10, R1, false }, { 403, 372, 19, 19, Circle, false }, { 362, 150, 19, 19, Circle, false },
    { 248, 130, 26, 10, R1, false }, { 432, 122, 19, 19, Circle, false }, { 302, 343, 19, 19, Circle, false },
    { 361, 126, 26, 10, R1, false }, { 391, 317, 19, 19, Circle, false }, { 294, 320, 26, 10, R1, false },
    { 286, 341, 19, 19, Circle, false }, { 327, 321, 26, 10, R1, false }, { 371, 317, 19, 19, Circle, false },
    { 268, 321, 26, 10, R1, false }, { 344, 341, 19, 19, Circle, false }, { 394, 320, 26, 10, R1, false },
    { 449, 369, 19, 19, Circle, false }, { 279, 346, 26, 10, R1, false }, { 430, 317, 19, 19, Circle, false },
    { 357, 319, 26, 10, R1, false }, { 474, 339, 19, 19, Circle, false }, { 342, 339, 19, 19, Circle, false },
    { 290, 318, 26, 10, R1, false }, { 483, 375, 19, 19, Circle, false }, { 297, 329, 26, 10, R1, false },
    { 320, 359, 19, 19, Circle, false }, { 260, 316, 26, 10, R1, false }, { 458, 361, 19, 19, Circle, false },
    { 424, 313, 19, 19, Circle, false }, { 344, 317, 26, 10, R1, false }, { 448, 382, 19, 19, Circle, false },
    { 359, 382, 19, 19, Circle, false }, { 280, 359, 26, 10, R1, false }, { 484, 349, 19, 19, Circle, false },
    { 359, 330, 26, 10, R1, false }, { 348, 333, 19, 19, Circle, false }, { 328, 149, 19, 19, Circle, false },
    { 399, 311, 26, 10, R1, false }, { 433, 331, 19, 19, Circle, false }, { 367, 149, 19, 19, Circle, false },
    { 427, 312, 26, 10, R1, false }, { 401, 305, 19, 19, Circle, false }, { 302, 149, 19, 19, Circle, false },
    { 275, 311, 26, 10, R1, false }, { 393, 330, 19, 19, Circle, false }, { 374, 149, 19, 19, Circle, false },
    { 462, 309, 26, 10, R1, false }, { 320, 160, 19, 19, Circle, false }, { 305, 374, 19, 19, Circle, false },
    { 319, 323, 26, 10, R1, false }, { 395, 329, 19, 19, Circle, false }, { 328, 149, 19, 19, Circle, false },
    { 323, 334, 26, 10, R1, false }, { 411, 310, 19, 19, Circle, false }, { 313, 314, 26, 10, R1, false },
    { 358, 334, 19, 19, Circle, false }, { 346, 313, 26, 10, R1, false }, { 414, 311, 19, 19, Circle, false },
    { 284, 315, 26, 10, R1, false }, { 326, 359, 19, 19, Circle, false }, { 411, 315, 26, 10, R1, false },
    { 439, 368, 19, 19, Circle, false }, { 274, 345, 26, 10, R1, false }, { 451, 309, 19, 19, Circle, false },
    { 379, 313, 26, 10, R1, false }, { 309, 336, 19, 19, Circle, false }, { 348, 336, 19, 19, Circle, false },
    { 282, 335, 19, 19, Circle, false }, { 355, 336, 19, 19, Circle, false }, { 376, 376, 19, 19, Circle, false },
    { 308, 336, 19, 19, Circle, false }, { 391, 331, 19, 19, Circle, false }, { 295, 333, 26, 10, R1, false },
    { 286, 354, 19, 19, Circle, false }, { 327, 333, 26, 10, R1, false }, { 396, 331, 19, 19, Circle, false },
    { 272, 333, 26, 10, R1, false }, { 310, 354, 19, 19, Circle, false }, { 393, 335, 26, 10, R1, false },
    { 446, 387, 19, 19, Circle, false }, { 282, 365, 26, 10, R1, false }, { 434, 330, 19, 19, Circle, false },
    { 361, 334, 26, 10, R1, false }, { 390, 331, 19, 19, Circle, false }, { 295, 333, 26, 10, R1, false },
    { 286, 355, 19, 19, Circle, false }, { 328, 334, 26, 10, R1, false }, { 393, 331, 19, 19, Circle, false },
    { 270, 334, 26, 10, R1, false }, { 308, 355, 19, 19, Circle, false }, { 392, 335, 26, 10, R1, false },
    { 459, 391, 19, 19, Circle, false }, { 288, 368, 26, 10, R1, false }, { 432, 331, 19, 19, Circle, false },
    { 360, 334, 26, 10, R1, false }, { 305, 159, 19, 19, Circle, false }, { 289, 356, 19, 19, Circle, false },
    { 345, 159, 19, 19, Circle, false }, { 332, 356, 19, 19, Circle, false }, { 263, 356, 19, 19, Circle, false },
    { 256, 160, 19, 19, Circle, false }, { 352, 160, 19, 19, Circle, false }, { 336, 357, 19, 19, Circle, false },
    { 306, 194, 19, 19, Circle, false }, { 305, 388, 19, 19, Circle, false }, { 305, 159, 19, 19, Circle, false },
    { 288, 356, 19, 19, Circle, false }, { 402, 279, 19, 19, Circle, false }, { 301, 281, 26, 10, R1, false },
    { 292, 302, 19, 19, Circle, false }, { 333, 282, 26, 10, R1, false }, { 398, 278, 19, 19, Circle, false },
    { 277, 283, 26, 10, R1, false }, { 351, 302, 19, 19, Circle, false }, { 398, 283, 26, 10, R1, false },
    { 431, 354, 19, 19, Circle, false }, { 265, 331, 26, 10, R1, false }, { 430, 277, 19, 19, Circle, false },
    { 360, 282, 26, 10, R1, false }, { 434, 332, 19, 19, Circle, false }, { 301, 312, 26, 10, R1, false },
    { 291, 331, 19, 19, Circle, false }, { 329, 311, 26, 10, R1, false }, { 411, 308, 19, 19, Circle, false },
    { 286, 311, 26, 10, R1, false }, { 314, 355, 19, 19, Circle, false }, { 396, 310, 26, 10, R1, false },
    { 437, 389, 19, 19, Circle, false }, { 271, 367, 26, 10, R1, false }, { 418, 331, 19, 19, Circle, false },
    { 368, 312, 26, 10, R1, false }, { 327, 321, 19, 19, Circle, false }, { 341, 322, 19, 19, Circle, false },
    { 277, 322, 19, 19, Circle, false }, { 349, 321, 19, 19, Circle, false }, { 332, 345, 19, 19, Circle, false },
    { 302, 322, 19, 19, Circle, false }, { 383, 332, 19, 19, Circle, false }, { 286, 334, 26, 10, R1, false },
    { 279, 355, 19, 19, Circle, false }, { 320, 334, 26, 10, R1, false }, { 387, 330, 19, 19, Circle, false },
    { 261, 335, 26, 10, R1, false }, { 299, 356, 19, 19, Circle, false }, { 383, 336, 26, 10, R1, false },
    { 410, 382, 19, 19, Circle, false }, { 265, 359, 26, 10, R1, false }, { 422, 331, 19, 19, Circle, false },
    { 350, 335, 26, 10, R1, false }, { 410, 305, 19, 19, Circle, false }, { 314, 307, 26, 10, R1, false },
    { 357, 327, 19, 19, Circle, false }, { 347, 308, 26, 10, R1, false }, { 412, 303, 19, 19, Circle, false },
    { 287, 307, 26, 10, R1, false }, { 362, 328, 19, 19, Circle, false }, { 410, 308, 26, 10, R1, false },
    { 467, 366, 19, 19, Circle, false }, { 270, 343, 26, 10, R1, false }, { 450, 305, 19, 19, Circle, false },
    { 378, 309, 26, 10, R1, false }, { 325, 351, 19, 19, Circle, false }, { 291, 182, 19, 19, Circle, false },
    { 333, 352, 19, 19, Circle, false }, { 330, 184, 19, 19, Circle, false }, { 268, 351, 19, 19, Circle, false },
    { 265, 184, 19, 19, Circle, false }, { 341, 351, 19, 19, Circle, false }, { 338, 183, 19, 19, Circle, false },
    { 323, 387, 19, 19, Circle, false }, { 304, 196, 19, 19, Circle, false }, { 294, 351, 19, 19, Circle, false },
    { 291, 182, 19, 19, Circle, false }, { 385, 151, 19, 19, Circle, false }, { 288, 153, 26, 10, R1, false },
    { 281, 175, 19, 19, Circle, false }, { 322, 156, 26, 10, R1, false }, { 388, 154, 19, 19, Circle, false },
    { 259, 160, 26, 10, R1, false }, { 298, 175, 19, 19, Circle, false }, { 383, 156, 26, 10, R1, false },
    { 443, 206, 19, 19, Circle, false }, { 266, 182, 26, 10, R1, false }, { 423, 151, 19, 19, Circle, false },
    { 350, 155, 26, 10, R1, false }, { 449, 333, 19, 19, Circle, false }, { 326, 311, 26, 10, R1, false },
    { 288, 332, 19, 19, Circle, false }, { 330, 313, 26, 10, R1, false }, { 409, 336, 19, 19, Circle, false },
    { 262, 315, 26, 10, R1, false }, { 315, 358, 19, 19, Circle, false }, { 398, 315, 26, 10, R1, false },
    { 448, 359, 19, 19, Circle, false }, { 282, 336, 26, 10, R1, false }, { 412, 331, 19, 19, Circle, false },
    { 359, 311, 26, 10, R1, false }, { 306, 323, 19, 19, Circle, false }, { 380, 52, 19, 19, Square, false },
    { 311, 102, 19, 19, Square, false }, { 345, 344, 19, 19, Circle, false }, { 433, 53, 19, 19, Square, false },
    { 332, 103, 19, 19, Square, false }, { 281, 343, 19, 19, Circle, false }, { 394, 53, 19, 19, Square, false },
    { 274, 103, 19, 19, Square, false }, { 352, 345, 19, 19, Circle, false }, { 428, 54, 19, 19, Square, false },
    { 400, 104, 19, 19, Square, false }, { 355, 359, 19, 19, Circle, false }, { 275, 108, 19, 19, Square, false },
    { 275, 58, 19, 19, Square, false }, { 299, 53, 19, 19, Square, false }, { 307, 344, 19, 19, Circle, false },
    { 364, 103, 19, 19, Square, false }, { 398, 324, 19, 19, Circle, false }, { 297, 328, 26, 10, R1, false },
    { 288, 346, 19, 19, Circle, false }, { 328, 328, 26, 10, R1, false }, { 344, 324, 19, 19, Circle, false },
    { 270, 329, 26, 10, R1, false }, { 347, 349, 19, 19, Circle, false }, { 396, 330, 26, 10, R1, false },
    { 464, 387, 19, 19, Circle, false }, { 294, 363, 26, 10, R1, false }, { 435, 323, 19, 19, Circle, false },
    { 364, 326, 26, 10, R1, false }, { 338, 323, 19, 19, Circle, false }, { 360, 324, 19, 19, Circle, false },
    { 295, 325, 19, 19, Circle, false }, { 366, 324, 19, 19, Circle, false }, { 371, 355, 19, 19, Circle, false },
    { 320, 323, 19, 19, Circle, false }, { 400, 324, 19, 19, Circle, false }, { 304, 328, 26, 10, R1, false },
    { 296, 349, 19, 19, Circle, false }, { 337, 329, 26, 10, R1, false }, { 338, 326, 19, 19, Circle, false },
    { 262, 329, 26, 10, R1, false }, { 310, 351, 19, 19, Circle, false }, { 394, 331, 26, 10, R1, false },
    { 462, 356, 19, 19, Circle, false }, { 295, 334, 26, 10, R1, false }, { 431, 323, 19, 19, Circle, false },
    { 360, 329, 26, 10, R1, false }, { 343, 344, 19, 19, Circle, false }, { 335, 345, 19, 19, Circle, false },
    { 278, 343, 19, 19, Circle, false }, { 351, 344, 19, 19, Circle, false }, { 351, 388, 19, 19, Circle, false },
    { 304, 344, 19, 19, Circle, false }, { 414, 161, 19, 19, Circle, false }, { 317, 164, 26, 10, R1, false },
    { 294, 186, 19, 19, Circle, false }, { 333, 165, 26, 10, R1, false }, { 349, 162, 19, 19, Circle, false },
    { 277, 164, 26, 10, R1, false }, { 353, 186, 19, 19, Circle, false }, { 401, 166, 26, 10, R1, false },
    { 440, 238, 19, 19, Circle, false }, { 290, 215, 26, 10, R1, false }, { 441, 162, 19, 19, Circle, false },
    { 368, 165, 26, 10, R1, false }, { 354, 332, 19, 19, Circle, false }, { 341, 332, 19, 19, Circle, false },
    { 299, 332, 19, 19, Circle, false }, { 373, 333, 19, 19, Circle, false }, { 376, 350, 19, 19, Circle, false },
    { 326, 331, 19, 19, Circle, false }, { 410, 300, 19, 19, Circle, false }, { 312, 304, 26, 10, R1, false },
    { 279, 325, 19, 19, Circle, false }, { 316, 305, 26, 10, R1, false }, { 345, 313, 19, 19, Circle, false },
    { 272, 317, 26, 10, R1, false }, { 353, 328, 19, 19, Circle, false }, { 405, 310, 26, 10, R1, false },
    { 431, 367, 19, 19, Circle, false }, { 285, 344, 26, 10, R1, false }, { 426, 316, 19, 19, Circle, false },
    { 354, 318, 26, 10, R1, false }, { 8, 8, 32, 32, Circle, true }, { 57, 8, 32, 32, Triangle, true },
    { 104, 8, 32, 32, Square, true }, { 153, 8, 32, 32, Cross, true }, { 5, 57, 39, 25, R1, true },
    { 55, 55, 36, 29, R2, true }, { 149, 53, 37, 37, Right, true }, { 198, 53, 37, 37, Up, true },
    { 5, 105, 39, 25, L1, true }, { 55, 103, 36, 29, L2, true }, { 149, 101, 37, 37, Down, true },
    { 198, 101, 37, 37, Left, true }, { 8, 151, 32, 34, Create, true }, { 55, 151, 32, 34, Options, true },
    { 8, 8, 32, 32, Circle, true }, { 57, 8, 32, 32, Triangle, true }, { 104, 8, 32, 32, Square, true },
    { 153, 8, 32, 32, Cross, true }, { 5, 57, 39, 25, R1, true }, { 55, 55, 36, 29, R2, true },
    { 149, 53, 37, 37, Right, true }, { 198, 53, 37, 37, Up, true }, { 5, 105, 39, 25, L1, true },
    { 55, 103, 36, 29, L2, true }, { 149, 101, 37, 37, Down, true }, { 198, 101, 37, 37, Left, true },
    { 8, 151, 32, 34, Create, true }, { 55, 151, 32, 34, Options, true }, { 8, 8, 32, 32, Circle, true },
    { 57, 8, 32, 32, Triangle, true }, { 104, 8, 32, 32, Square, true }, { 153, 8, 32, 32, Cross, true },
    { 5, 57, 39, 25, R1, true }, { 55, 55, 36, 29, R2, true }, { 149, 53, 37, 37, Right, true },
    { 198, 53, 37, 37, Up, true }, { 5, 105, 39, 25, L1, true }, { 55, 103, 36, 29, L2, true },
    { 149, 101, 37, 37, Down, true }, { 198, 101, 37, 37, Left, true }, { 8, 151, 32, 34, Create, true },
    { 55, 151, 32, 34, Options, true }, { 8, 8, 32, 32, Circle, true }, { 57, 8, 32, 32, Triangle, true },
    { 104, 8, 32, 32, Square, true }, { 153, 8, 32, 32, Cross, true }, { 5, 57, 39, 25, R1, true },
    { 55, 55, 36, 29, R2, true }, { 149, 53, 37, 37, Right, true }, { 198, 53, 37, 37, Up, true },
    { 5, 105, 39, 25, L1, true }, { 55, 103, 36, 29, L2, true }, { 149, 101, 37, 37, Down, true },
    { 198, 101, 37, 37, Left, true }, { 8, 151, 32, 34, Create, true }, { 55, 151, 32, 34, Options, true },
    { 8, 8, 32, 32, Circle, true }, { 57, 8, 32, 32, Triangle, true }, { 104, 8, 32, 32, Square, true },
    { 153, 8, 32, 32, Cross, true }, { 5, 57, 39, 25, R1, true }, { 55, 55, 36, 29, R2, true },
    { 149, 53, 37, 37, Right, true }, { 198, 53, 37, 37, Up, true }, { 5, 105, 39, 25, L1, true },
    { 55, 103, 36, 29, L2, true }, { 149, 101, 37, 37, Down, true }, { 198, 101, 37, 37, Left, true },
    { 8, 151, 32, 34, Create, true }, { 55, 151, 32, 34, Options, true }, { 8, 8, 32, 32, Circle, true },
    { 57, 8, 32, 32, Triangle, true }, { 104, 8, 32, 32, Square, true }, { 153, 8, 32, 32, Cross, true },
    { 5, 57, 39, 25, R1, true }, { 55, 55, 36, 29, R2, true }, { 149, 53, 37, 37, Right, true },
    { 198, 53, 37, 37, Up, true }, { 5, 105, 39, 25, L1, true }, { 55, 103, 36, 29, L2, true },
    { 149, 101, 37, 37, Down, true }, { 198, 101, 37, 37, Left, true }, { 8, 151, 32, 34, Create, true },
    { 55, 151, 32, 34, Options, true }, { 10, 10, 237, 153, Pad, true }, { 353, 380, 19, 19, Circle, false },
    { 317, 383, 26, 10, R1, false }, { 363, 358, 19, 19, Circle, false }, { 327, 361, 26, 10, R1, false },
    { 387, 380, 19, 19, Circle, false }, { 351, 383, 26, 10, R1, false }, { 363, 382, 19, 19, Circle, false },
    { 327, 385, 26, 10, R1, false }, { 365, 363, 19, 19, Circle, false }, { 323, 366, 26, 10, R1, false },
    { 363, 381, 19, 19, Circle, false }, { 327, 384, 26, 10, R1, false }, { 396, 343, 19, 19, Circle, false },
    { 301, 346, 26, 10, R1, false }, { 281, 363, 19, 19, Circle, false }, { 322, 344, 26, 10, R1, false },
    { 395, 357, 19, 19, Circle, false }, { 266, 363, 26, 10, R1, false }, { 306, 361, 19, 19, Circle, false },
    { 391, 342, 26, 10, R1, false }, { 455, 374, 19, 19, Circle, false }, { 280, 353, 26, 10, R1, false },
    { 427, 349, 19, 19, Circle, false }, { 355, 353, 26, 10, R1, false }, { 399, 354, 19, 19, Circle, false },
    { 301, 356, 26, 10, R1, false }, { 404, 352, 19, 19, Circle, false }, { 463, 332, 26, 10, R1, false },
    { 247, 375, 19, 19, Circle, false }, { 376, 353, 26, 10, R1, false }, { 352, 377, 19, 19, Circle, false },
    { 400, 357, 26, 10, R1, false }, { 445, 382, 19, 19, Circle, false }, { 280, 358, 26, 10, R1, false },
    { 432, 379, 19, 19, Circle, false }, { 360, 383, 26, 10, R1, false }, { 0, 0, 512, 512, Controls, false },
    { 0, 0, 512, 512, Controls, false }, { 0, 0, 512, 512, Controls, false }, { 0, 0, 512, 512, Controls, false },
    { 0, 0, 512, 512, Controls, false }, { 307, 126, 30, 19, L2, false }, { 274, 154, 29, 20, R2, false },
    { 141, 256, 29, 20, R2, false }, { 104, 274, 29, 20, L2, false }, { 284, 332, 30, 20, R2, false },
    { 323, 366, 29, 20, L2, false }, { 307, 126, 30, 19, L2, false }, { 274, 154, 29, 20, R2, false },
    { 141, 256, 29, 20, R2, false }, { 104, 274, 29, 20, L2, false }, { 284, 332, 30, 20, R2, false },
    { 323, 366, 29, 20, L2, false }, { 307, 126, 30, 19, L2, false }, { 274, 154, 29, 20, R2, false },
    { 141, 256, 29, 20, R2, false }, { 104, 274, 29, 20, L2, false }, { 284, 332, 30, 20, R2, false },
    { 323, 366, 29, 20, L2, false }, { 307, 126, 30, 19, L2, false }, { 274, 154, 29, 20, R2, false },
    { 141, 256, 29, 20, R2, false }, { 104, 274, 29, 20, L2, false }, { 284, 332, 30, 20, R2, false },
    { 323, 366, 29, 20, L2, false }, { 307, 126, 30, 19, L2, false }, { 274, 154, 29, 20, R2, false },
    { 141, 256, 29, 20, R2, false }, { 104, 274, 29, 20, L2, false }, { 284, 332, 30, 20, R2, false },
    { 323, 366, 29, 20, L2, false }, { 222, 355, 25, 24, Circle, false }, { 182, 384, 25, 24, Cross, false },
    { 229, 355, 25, 24, Cross, false }, { 123, 383, 25, 24, Cross, false }, { 384, 356, 25, 24, Cross, false },
    { 185, 378, 25, 24, Circle, false }, { 188, 378, 25, 24, Circle, false },
};
const Entry Entries[] = {
    { 0x687E347F1AB5B031ull, 0, 14 },   // i001_90.tm2
    { 0x848F325AE6B9F80Full, 14, 3 },   // id300.pac
    { 0x84D067118EB83222ull, 17, 2 },   // id300.pac
    { 0x23967BFAB69FF30Cull, 19, 2 },   // id330.pac
    { 0xB981B0CB872282BEull, 21, 2 },   // id330F.pac
    { 0xDAA68CB14CBEAA2Aull, 23, 2 },   // id330G.pac
    { 0xCC512A60F06530B4ull, 25, 2 },   // id330I.pac
    { 0xE457253788072F1Full, 27, 2 },   // id330J.pac
    { 0x37FBFBAF621EC60Dull, 29, 2 },   // id330S.pac
    { 0xBF356FF60824FD72ull, 31, 2 },   // id331.pac
    { 0xDADD0111C657DE41ull, 33, 2 },   // id331F.pac
    { 0xA94F31A52CE1C51Eull, 35, 2 },   // id331G.pac
    { 0xF6F0275ECDDC5493ull, 37, 2 },   // id331I.pac
    { 0xC43FCE21CE61E62Eull, 39, 2 },   // id331J.pac
    { 0xBB1FF7B01EAEF80Cull, 41, 2 },   // id331S.pac
    { 0xF2CEB72A460F8BF9ull, 43, 3 },   // id332.pac
    { 0x646687887B7183AAull, 46, 3 },   // id332F.pac
    { 0xC37A896A92CCF918ull, 49, 3 },   // id332G.pac
    { 0x4925DABCEEFEB9A2ull, 52, 3 },   // id332I.pac
    { 0x296A898E02D09668ull, 55, 3 },   // id332J.pac
    { 0x9045B28ECA391A71ull, 58, 3 },   // id332S.pac
    { 0xC4B38862F9385A51ull, 61, 3 },   // id333.pac
    { 0x1EF185A667A3F610ull, 64, 3 },   // id333F.pac
    { 0x18E41C29B929C625ull, 67, 3 },   // id333G.pac
    { 0x31A34AAE8DB4709Bull, 70, 3 },   // id333I.pac
    { 0xE7577FDB67DCF185ull, 73, 3 },   // id333J.pac
    { 0x3F8E21B3B08F8347ull, 76, 3 },   // id333S.pac
    { 0x321CC430B535D49Full, 79, 2 },   // id334.pac
    { 0xF9A315FB55CDB96Aull, 81, 2 },   // id334F.pac
    { 0xBA7F1C3032CCF325ull, 83, 2 },   // id334G.pac
    { 0xE13B9ED41BEBD9A0ull, 85, 2 },   // id334I.pac
    { 0xA407DBA1C16527FFull, 87, 2 },   // id334J.pac
    { 0x0258B1D4B5046585ull, 89, 2 },   // id334S.pac
    { 0x3B12F05C15992F8Dull, 91, 2 },   // id335.pac
    { 0x70258DACB871596Eull, 93, 2 },   // id335F.pac
    { 0xD1C8EEAE21475BEAull, 95, 2 },   // id335G.pac
    { 0x9D36CD05A7DF75E6ull, 97, 2 },   // id335I.pac
    { 0xD2F1CF03F716897Full, 99, 2 },   // id335J.pac
    { 0x62C97CC4F8C934E7ull, 101, 2 },   // id335S.pac
    { 0xE900D03EDDCF9744ull, 103, 2 },   // id336.pac
    { 0xF5B35E1AEB9B606Cull, 105, 2 },   // id336F.pac
    { 0x2DB12881444C2A3Eull, 107, 2 },   // id336G.pac
    { 0x0DDA87F1256F11ECull, 109, 2 },   // id336I.pac
    { 0xEDE84877C13200CCull, 111, 2 },   // id336J.pac
    { 0x6B5677C6FF88C6E4ull, 113, 2 },   // id336S.pac
    { 0xA67B0E9F95D3F720ull, 115, 3 },   // id337.pac
    { 0x8DA3758B0E3C6541ull, 118, 3 },   // id337F.pac
    { 0xB5DA7B1C2034AA72ull, 121, 3 },   // id337G.pac
    { 0x4005A2A15FD542BEull, 124, 3 },   // id337I.pac
    { 0x9E66088D83619FDAull, 127, 3 },   // id337J.pac
    { 0x14418C540AEDA432ull, 130, 3 },   // id337S.pac
    { 0x0E5D7DE06CAF7A1Cull, 133, 2 },   // id338.pac
    { 0x6964B6216DB91BF2ull, 135, 2 },   // id338F.pac
    { 0xED2AEC11881E35DDull, 137, 2 },   // id338G.pac
    { 0xDA4B3597F7ED3A55ull, 139, 2 },   // id338I.pac
    { 0x298E5E9C5A5DB0D3ull, 141, 2 },   // id338J.pac
    { 0x2A87F2FA8361603Full, 143, 2 },   // id338S.pac
    { 0xC8164C6E31398629ull, 145, 3 },   // id339.pac
    { 0x6593D8BBFF750F2Full, 148, 2 },   // id339F.pac
    { 0x7138E72300EF2A68ull, 150, 2 },   // id339G.pac
    { 0x06BC90959190B4FFull, 152, 3 },   // id339I.pac
    { 0x4465338D1253CB4Cull, 155, 3 },   // id339J.pac
    { 0xE6909857C723D53Dull, 158, 2 },   // id339S.pac
    { 0xDF87C437D3660F83ull, 160, 3 },   // id342.pac
    { 0x2D0E6C523FC00AF2ull, 163, 3 },   // id342F.pac
    { 0xAEB9DE2796292502ull, 166, 3 },   // id342G.pac
    { 0xB624ADCACA873335ull, 169, 3 },   // id342I.pac
    { 0xCFD5551E4FD0F858ull, 172, 3 },   // id342J.pac
    { 0x0F0F31DED154E949ull, 175, 3 },   // id342S.pac
    { 0x26FAD5584AF205E4ull, 178, 2 },   // id343.pac
    { 0xB027E2AB72E77574ull, 180, 2 },   // id343F.pac
    { 0x01247F01935F83C6ull, 182, 2 },   // id343G.pac
    { 0x5666FF8DF3274338ull, 184, 2 },   // id343I.pac
    { 0xBD346E36062FD6DFull, 186, 2 },   // id343J.pac
    { 0x79320B46EFC1D8BBull, 188, 2 },   // id343S.pac
    { 0xC71AD03C54AD6BDFull, 190, 1 },   // id344.pac
    { 0xEDDD76631F814766ull, 191, 1 },   // id344F.pac
    { 0x047DA127D408C7BBull, 192, 1 },   // id344G.pac
    { 0x785772AD56D6C81Eull, 193, 1 },   // id344I.pac
    { 0xAD5793CB0995B12Dull, 194, 1 },   // id344J.pac
    { 0x477DC944BFFA447Bull, 195, 1 },   // id344S.pac
    { 0x8ECBB6AA063283EAull, 196, 2 },   // id345.pac
    { 0x0AD602F480696B7Cull, 198, 2 },   // id345F.pac
    { 0x336C6ED7A9A4DF6Full, 200, 2 },   // id345G.pac
    { 0x2D39130F2AFD46D1ull, 202, 2 },   // id345I.pac
    { 0xB379AEB510A9438Dull, 204, 2 },   // id345J.pac
    { 0x07080D083257CF65ull, 206, 2 },   // id345S.pac
    { 0x559BAD46888F0E65ull, 208, 2 },   // id346.pac
    { 0x4666E1713D5E50FCull, 210, 2 },   // id346F.pac
    { 0x7F037670E228D0B5ull, 212, 2 },   // id346G.pac
    { 0x74CD735D845EFC41ull, 214, 2 },   // id346I.pac
    { 0x528B3097B57FCA73ull, 216, 2 },   // id346J.pac
    { 0xEE8840E377B14E82ull, 218, 2 },   // id346S.pac
    { 0x97544CFADADC46DBull, 220, 2 },   // id347.pac
    { 0x93B3134DB0F758C4ull, 222, 2 },   // id347F.pac
    { 0x531031DBBD087FD1ull, 224, 2 },   // id347G.pac
    { 0x84FF02F997E9A892ull, 226, 2 },   // id347I.pac
    { 0xEF46D2582E39E63Bull, 228, 2 },   // id347J.pac
    { 0x2AA72973D435E274ull, 230, 2 },   // id347S.pac
    { 0x7A1D9592B9EF83D6ull, 232, 2 },   // id348.pac
    { 0x8AA52BBAE0C5B94Eull, 234, 2 },   // id348F.pac
    { 0x5A4AC5D86003F1ACull, 236, 2 },   // id348G.pac
    { 0x189905C6164D996Cull, 238, 2 },   // id348I.pac
    { 0x31F3AFBA58151061ull, 240, 2 },   // id348J.pac
    { 0xFAEB00233081C7A4ull, 242, 2 },   // id348S.pac
    { 0xAAF08DB405DEE8D5ull, 244, 2 },   // id349.pac
    { 0x9C48FF779D6A99C5ull, 246, 2 },   // id349F.pac
    { 0xD39BCD97F9B02DD5ull, 248, 2 },   // id349G.pac
    { 0xC3D3A3C180BE27CCull, 250, 2 },   // id349I.pac
    { 0xD31D1DE5F7A07BBEull, 252, 2 },   // id349J.pac
    { 0xDEEC9BAE9258CD94ull, 254, 2 },   // id349S.pac
    { 0xA99C8D900B8BDCE4ull, 256, 1 },   // id350.pac
    { 0xD507D240C2E18B03ull, 257, 1 },   // id350F.pac
    { 0xFDCCA8A8D68A70D4ull, 258, 1 },   // id350G.pac
    { 0x5659B01C799DCE90ull, 259, 1 },   // id350I.pac
    { 0xD03ECF0F3C9CBFB4ull, 260, 1 },   // id350J.pac
    { 0xF7EBD82FC3B0591Full, 261, 1 },   // id350S.pac
    { 0x23510B59ABB6F912ull, 262, 2 },   // id351.pac
    { 0xCFDCBAC0A2D6A33Cull, 264, 2 },   // id351F.pac
    { 0x1F975CD4F230C2AAull, 266, 2 },   // id351G.pac
    { 0x6D4937532CE9C7C1ull, 268, 2 },   // id351I.pac
    { 0xB3311D16411AE3AAull, 270, 2 },   // id351J.pac
    { 0x726970679B94CFDBull, 272, 2 },   // id351S.pac
    { 0x9E971B2258779895ull, 274, 2 },   // id352.pac
    { 0x9EDB7011D7424B1Bull, 276, 2 },   // id352F.pac
    { 0x14515FF2648C45F1ull, 278, 2 },   // id352G.pac
    { 0xBFBA7300BBE90F71ull, 280, 2 },   // id352I.pac
    { 0x0C278C6500F160E1ull, 282, 2 },   // id352J.pac
    { 0x15CB8977B2A92BE1ull, 284, 2 },   // id352S.pac
    { 0xF231FB61B23F18F8ull, 286, 2 },   // id353.pac
    { 0x213F77612CCCD778ull, 288, 2 },   // id353F.pac
    { 0xDE5F3DDB997BAB41ull, 290, 2 },   // id353G.pac
    { 0x2BF69FBD924BC5F4ull, 292, 2 },   // id353I.pac
    { 0xE5AE58A1DAF943DBull, 294, 2 },   // id353J.pac
    { 0x6B5D322C3A056E13ull, 296, 2 },   // id353S.pac
    { 0x2EA2C6DB39F47DC5ull, 298, 2 },   // id354.pac
    { 0xE9F7C1ADE7A625E6ull, 300, 2 },   // id354F.pac
    { 0x42CE0DE80EAE50DAull, 302, 2 },   // id354G.pac
    { 0x3538D4384153B70Bull, 304, 2 },   // id354I.pac
    { 0xF86252B349CAB972ull, 306, 2 },   // id354J.pac
    { 0xC9CDE1B2E5EB682Dull, 308, 2 },   // id354S.pac
    { 0xE48EE51325444C55ull, 310, 2 },   // id355.pac
    { 0x449510D98A05DA68ull, 312, 2 },   // id355F.pac
    { 0x1AADBCD3EBD8085Eull, 314, 2 },   // id355G.pac
    { 0x49832C11FD51972Dull, 316, 2 },   // id355I.pac
    { 0x170DB40FD996379Bull, 318, 2 },   // id355J.pac
    { 0xF0117F938CCB0085ull, 320, 2 },   // id355S.pac
    { 0x70CFDD6D73191481ull, 322, 3 },   // id356.pac
    { 0x818FD6352FCF9B0Cull, 325, 3 },   // id356F.pac
    { 0xC50C3EC96C3C510Full, 328, 3 },   // id356G.pac
    { 0xC8DAF0A2F006C4BEull, 331, 3 },   // id356I.pac
    { 0xCEA96342866F0E76ull, 334, 3 },   // id356J.pac
    { 0xBB0C0518919A5D85ull, 337, 3 },   // id356S.pac
    { 0x82E9FEFF7C093302ull, 340, 2 },   // id358.pac
    { 0xE3EAE0F49DF7037Bull, 342, 2 },   // id358F.pac
    { 0x5C29A95CA9A62B55ull, 344, 2 },   // id358G.pac
    { 0x26130B7F29F714D9ull, 346, 2 },   // id358I.pac
    { 0x8D68377FCAC30C27ull, 348, 2 },   // id358J.pac
    { 0xB60AADC192C5A8E6ull, 350, 2 },   // id358S.pac
    { 0x501DA41CF2967FE5ull, 352, 1 },   // id359.pac
    { 0xDB70F7DB4A3B7A42ull, 353, 1 },   // id359F.pac
    { 0xFF9B19EA5CF1CECDull, 354, 1 },   // id359G.pac
    { 0xFE2077080F00AB2Eull, 355, 1 },   // id359I.pac
    { 0x5FF75095AA8DCD32ull, 356, 1 },   // id359J.pac
    { 0xBF0362C12E6DE3A8ull, 357, 1 },   // id359S.pac
    { 0x6F6815040B13E0EEull, 358, 2 },   // id360.pac
    { 0xB7CC2662592C6E1Full, 360, 2 },   // id360F.pac
    { 0x57387646E36699CDull, 362, 2 },   // id360G.pac
    { 0x0A7329B730856016ull, 364, 2 },   // id360I.pac
    { 0xB8BA5521CBF3F353ull, 366, 2 },   // id360J.pac
    { 0x54D99F0BB7DB4EF1ull, 368, 2 },   // id360S.pac
    { 0x96DE42D13A2839AFull, 370, 1 },   // id362.pac
    { 0xBD9A7E2EAF39E8C2ull, 371, 1 },   // id362F.pac
    { 0xB8A5258C28B535BDull, 372, 1 },   // id362G.pac
    { 0xE06FBCDD258F4A77ull, 373, 1 },   // id362I.pac
    { 0x68E3D2C19D26A046ull, 374, 1 },   // id362J.pac
    { 0xEB99D0F1CD46C9B9ull, 375, 1 },   // id362S.pac
    { 0xF6C807E3D12CA3CEull, 376, 2 },   // id364.pac
    { 0x2B1FFDA2FE726ED7ull, 378, 2 },   // id364F.pac
    { 0x5E81DFA346570195ull, 380, 2 },   // id364G.pac
    { 0xBD3D2C5CC14FB47Eull, 382, 2 },   // id364I.pac
    { 0x256B5B4AAA1A531Cull, 384, 2 },   // id364J.pac
    { 0xA2AA814D151C2DC0ull, 386, 2 },   // id364S.pac
    { 0x17CC77FA0D2A3AC5ull, 388, 1 },   // id365.pac
    { 0xC83BEF6CFF255BFAull, 389, 1 },   // id365F.pac
    { 0x45D2DB08F74BE166ull, 390, 1 },   // id365G.pac
    { 0x0491CB664E9A475Bull, 391, 1 },   // id365I.pac
    { 0x98CC7EE9CD6001C9ull, 392, 1 },   // id365J.pac
    { 0x5BFF0863890C45BBull, 393, 1 },   // id365S.pac
    { 0x97EA1C41C7C871C6ull, 394, 2 },   // id366.pac
    { 0xA25BC0DC3BB419F1ull, 396, 2 },   // id366F.pac
    { 0xE467E315F1E3C8A3ull, 398, 2 },   // id366G.pac
    { 0x9C51B5036590938Full, 400, 2 },   // id366I.pac
    { 0x186B17A556FD1243ull, 402, 2 },   // id366J.pac
    { 0x1A5FF7A16461A22Dull, 404, 2 },   // id366S.pac
    { 0x889095A81A66C277ull, 406, 14 },   // id430.pac
    { 0xD61DE6EB72886727ull, 420, 14 },   // id435.pac
    { 0x04E1642EE0A5E3D7ull, 434, 14 },   // id435F.pac
    { 0x2A58163013792296ull, 448, 14 },   // id435G.pac
    { 0x06308766F3BD0A78ull, 462, 14 },   // id435I.pac
    { 0xAAE6757C037608E5ull, 476, 14 },   // id435S.pac
    { 0x5B897A4967B34F3Full, 490, 1 },   // id440.pac
    { 0xEF809EDEB3FC5FEFull, 491, 2 },   // id6502.pac
    { 0x23BF609A982420ADull, 493, 2 },   // id6502F.pac
    { 0x5B55ACF62B591213ull, 495, 2 },   // id6502G.pac
    { 0xEF46B480BEEEA83Bull, 497, 2 },   // id6502I.pac
    { 0xF5BB311BD2632C34ull, 499, 2 },   // id6502J.pac
    { 0xB0101FEEE320FF86ull, 501, 2 },   // id6502S.pac
    { 0x89323B24AB26588Full, 503, 2 },   // id6503.pac
    { 0x609EC49F7D4FE82Cull, 505, 2 },   // id6503F.pac
    { 0xAC467C37E4C1280Cull, 507, 2 },   // id6503G.pac
    { 0x88181AC30579001Full, 509, 2 },   // id6503I.pac
    { 0xEB778ECF2AE440A6ull, 511, 2 },   // id6503J.pac
    { 0xDAFE1C340116C4B3ull, 513, 2 },   // id6503S.pac
    { 0x3C7B43B13533D84Full, 515, 2 },   // id6504.pac
    { 0xB642A1D3D9DD30C1ull, 517, 2 },   // id6504F.pac
    { 0x1BAC7CF5B2F98ABDull, 519, 2 },   // id6504G.pac
    { 0x3E9969E5A0219015ull, 521, 2 },   // id6504I.pac
    { 0x5901FF8BC898349Bull, 523, 2 },   // id6504J.pac
    { 0x3443CBC33EC5547Cull, 525, 2 },   // id6504S.pac
    { 0x0476D79B70D3B296ull, 527, 1 },   // id801.pac
    { 0x7C944E959898FBD2ull, 528, 1 },   // id801F.pac
    { 0xEC62D9BAE22F5EFDull, 529, 1 },   // id801G.pac
    { 0xBB1FD13AF7423D2Dull, 530, 1 },   // id801I.pac
    { 0xC695E924DBD9690Dull, 531, 1 },   // id801S.pac
    { 0x68338901B90A1206ull, 532, 6 },   // id817V.pac
    { 0x31A976D923B2034Full, 538, 6 },   // id817VF.pac
    { 0x4826FD591527724Cull, 544, 6 },   // id817VG.pac
    { 0x79232DE96ADD75A7ull, 550, 6 },   // id817VI.pac
    { 0x42893FB81BCFC6BFull, 556, 6 },   // id817VS.pac
    { 0x76CBA22872BC1225ull, 562, 1 },   // id960.pac
    { 0x74BE8E9247C80652ull, 563, 1 },   // id960.pac
    { 0x41D57DC3862F2919ull, 564, 1 },   // id960.pac
    { 0x5C885659530051F0ull, 565, 1 },   // id960.pac
    { 0x4AE21A4003D845DBull, 566, 1 },   // id960.pac
    { 0x70AF21C4ACFF0B4Eull, 567, 1 },   // id960.pac
    { 0x62D86660CAC860EBull, 568, 1 },   // id960.pac
};
