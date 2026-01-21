/****************************************************************************************************************
* Copyright: © 2018-2025 Ozan Nurettin Süel (aka UIManufaktur) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UIManufaktur)
*****************************************************************************************************************/
module sqlcompiler.ast;

import std.conv : to;

/// Base class for all AST nodes
abstract class ASTNode {
    abstract override string toString() const;
}

/// Represents a SQL data type
class DataType : ASTNode {
    string typeName;
    int size;  // for VARCHAR(size), etc.
    
    this(string typeName, int size = 0) {
        this.typeName = typeName;
        this.size = size;
    }
    
    override string toString() const {
        if (size > 0) {
            return typeName ~ "(" ~ size.to!string ~ ")";
        }
        return typeName;
    }
}

/// Represents an identifier (table name, column name, etc.)
class Identifier : ASTNode {
    string name;
    
    this(string name) {
        this.name = name;
    }
    
    override string toString() const {
        return name;
    }
}

/// Base class for expressions
abstract class Expression : ASTNode {}

/// Literal value expression
class LiteralExpression : Expression {
    string value;
    
    this(string value) {
        this.value = value;
    }
    
    override string toString() const {
        return value;
    }
}

/// Column reference expression
class ColumnExpression : Expression {
    string tableName;  // optional
    string columnName;
    
    this(string columnName, string tableName = null) {
        this.columnName = columnName;
        this.tableName = tableName;
    }
    
    override string toString() const {
        if (tableName) {
            return tableName ~ "." ~ columnName;
        }
        return columnName;
    }
}

/// Binary operation expression (e.g., a + b, x = y)
class BinaryExpression : Expression {
    Expression left;
    string operator;
    Expression right;
    
    this(Expression left, string operator, Expression right) {
        this.left = left;
        this.operator = operator;
        this.right = right;
    }
    
    override string toString() const {
        return "(" ~ left.toString() ~ " " ~ operator ~ " " ~ right.toString() ~ ")";
    }
}

/// Unary operation expression (e.g., NOT x)
class UnaryExpression : Expression {
    string operator;
    Expression operand;
    
    this(string operator, Expression operand) {
        this.operator = operator;
        this.operand = operand;
    }
    
    override string toString() const {
        return operator ~ " " ~ operand.toString();
    }
}

/// Function call expression
class FunctionCallExpression : Expression {
    string functionName;
    Expression[] arguments;
    
    this(string functionName, Expression[] arguments = []) {
        this.functionName = functionName;
        this.arguments = arguments;
    }
    
    override string toString() const {
        string args = "";
        foreach (i, arg; arguments) {
            if (i > 0) args ~= ", ";
            args ~= arg.toString();
        }
        return functionName ~ "(" ~ args ~ ")";
    }
}

/// Column definition in CREATE TABLE
class ColumnDefinition : ASTNode {
    string name;
    DataType type;
    bool isPrimaryKey;
    bool isNotNull;
    bool isUnique;
    Expression defaultValue;
    
    this(string name, DataType type) {
        this.name = name;
        this.type = type;
        this.isPrimaryKey = false;
        this.isNotNull = false;
        this.isUnique = false;
    }
    
    override string toString() const {
        string result = name ~ " " ~ type.toString();
        if (isPrimaryKey) result ~= " PRIMARY KEY";
        if (isNotNull) result ~= " NOT NULL";
        if (isUnique) result ~= " UNIQUE";
        if (defaultValue) result ~= " DEFAULT " ~ defaultValue.toString();
        return result;
    }
}

/// Base class for SQL statements
abstract class Statement : ASTNode {}

/// SELECT statement
class SelectStatement : Statement {
    Expression[] columns;
    Identifier[] tables;
    Expression whereClause;
    Expression[] groupBy;
    Expression havingClause;
    Expression[] orderBy;
    int limit;
    int offset;
    bool distinct;
    
    this() {
        this.limit = -1;
        this.offset = -1;
        this.distinct = false;
    }
    
    override string toString() const {
        string result = "SELECT ";
        if (distinct) result ~= "DISTINCT ";
        
        foreach (i, col; columns) {
            if (i > 0) result ~= ", ";
            result ~= col.toString();
        }
        
        result ~= " FROM ";
        foreach (i, table; tables) {
            if (i > 0) result ~= ", ";
            result ~= table.toString();
        }
        
        if (whereClause) {
            result ~= " WHERE " ~ whereClause.toString();
        }
        
        if (groupBy.length > 0) {
            result ~= " GROUP BY ";
            foreach (i, expr; groupBy) {
                if (i > 0) result ~= ", ";
                result ~= expr.toString();
            }
        }
        
        if (havingClause) {
            result ~= " HAVING " ~ havingClause.toString();
        }
        
        if (orderBy.length > 0) {
            result ~= " ORDER BY ";
            foreach (i, expr; orderBy) {
                if (i > 0) result ~= ", ";
                result ~= expr.toString();
            }
        }
        
        if (limit >= 0) {
            result ~= " LIMIT " ~ limit.to!string;
        }
        
        if (offset >= 0) {
            result ~= " OFFSET " ~ offset.to!string;
        }
        
        return result;
    }
}

/// INSERT statement
class InsertStatement : Statement {
    Identifier tableName;
    string[] columns;
    Expression[][] values;
    
    this(Identifier tableName) {
        this.tableName = tableName;
    }
    
    override string toString() const {
        string result = "INSERT INTO " ~ tableName.toString();
        
        if (columns.length > 0) {
            result ~= " (";
            foreach (i, col; columns) {
                if (i > 0) result ~= ", ";
                result ~= col;
            }
            result ~= ")";
        }
        
        result ~= " VALUES ";
        foreach (i, valueRow; values) {
            if (i > 0) result ~= ", ";
            result ~= "(";
            foreach (j, val; valueRow) {
                if (j > 0) result ~= ", ";
                result ~= val.toString();
            }
            result ~= ")";
        }
        
        return result;
    }
}

/// UPDATE statement
class UpdateStatement : Statement {
    Identifier tableName;
    string[] columns;
    Expression[] values;
    Expression whereClause;
    
    this(Identifier tableName) {
        this.tableName = tableName;
    }
    
    override string toString() const {
        string result = "UPDATE " ~ tableName.toString() ~ " SET ";
        
        foreach (i, col; columns) {
            if (i > 0) result ~= ", ";
            result ~= col ~ " = " ~ values[i].toString();
        }
        
        if (whereClause) {
            result ~= " WHERE " ~ whereClause.toString();
        }
        
        return result;
    }
}

/// DELETE statement
class DeleteStatement : Statement {
    Identifier tableName;
    Expression whereClause;
    
    this(Identifier tableName) {
        this.tableName = tableName;
    }
    
    override string toString() const {
        string result = "DELETE FROM " ~ tableName.toString();
        
        if (whereClause) {
            result ~= " WHERE " ~ whereClause.toString();
        }
        
        return result;
    }
}

/// CREATE TABLE statement
class CreateTableStatement : Statement {
    Identifier tableName;
    ColumnDefinition[] columns;
    
    this(Identifier tableName) {
        this.tableName = tableName;
    }
    
    override string toString() const {
        string result = "CREATE TABLE " ~ tableName.toString() ~ " (";
        
        foreach (i, col; columns) {
            if (i > 0) result ~= ", ";
            result ~= col.toString();
        }
        
        result ~= ")";
        return result;
    }
}

/// DROP TABLE statement
class DropTableStatement : Statement {
    Identifier tableName;
    
    this(Identifier tableName) {
        this.tableName = tableName;
    }
    
    override string toString() const {
        return "DROP TABLE " ~ tableName.toString();
    }
}
