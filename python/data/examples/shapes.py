import math


class Shape:
    def area(self):
        raise NotImplementedError

    def __lt__(self, other):
        return self.area() < other.area()

    def __str__(self):
        return f"{type(self).__name__:<10}{self.area():>8.2f}"


class Circle(Shape):
    def __init__(self, radius):
        self.radius = radius

    def area(self):
        return math.pi * self.radius ** 2


class Rectangle(Shape):
    def __init__(self, width, height):
        self.width, self.height = width, height

    def area(self):
        return self.width * self.height


class Square(Rectangle):
    def __init__(self, side):
        super().__init__(side, side)


shapes = [Circle(1.5), Rectangle(2, 5), Square(3)]
for shape in sorted(shapes):
    print(shape)
print("Total", round(sum(shape.area() for shape in shapes), 3))

try:
    Shape().area()
except NotImplementedError as error:
    print("Failed:", type(error).__name__)
